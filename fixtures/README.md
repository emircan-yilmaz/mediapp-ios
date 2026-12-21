# Shared test fixtures

The scheduling engine is written three times: in the backend (C#), on Android (Kotlin) and on iOS (Swift). These files check that all three compute the same results: `schedules/` the dose times, `as-needed/` the state of medications taken when needed.

This folder lives in the backend repository, and the Android and iOS repositories each carry a copy. When a file is added or changed, the copies need the same change; otherwise the engines test different contracts.

## Format

`schedules/*.json`:

```json
{
  "description": "Every day at 08:00 and 20:00",
  "timeZone": "Europe/Istanbul",
  "schedule": {
    "startDate": "2026-12-01",
    "endDate": null,
    "rule": { "kind": "daily", "times": ["20:00", "08:00"] }
  },
  "from": "2026-12-01",
  "to": "2026-12-03",
  "expected": ["2026-12-01T08:00:00+03:00", "..."]
}
```

- `rule` has the same form as in the API and the database.
- `from`, `to`, `startDate` and `endDate` are calendar days in the time zone, all inclusive.
- `expected` is in time order. Each item carries the local time together with the offset at that moment.
- `taken` is optional: it gives when planned doses were actually taken (`[{ "scheduledFor": "...", "takenAt": "..." }]`). The files that test shifting doses have it.

## Rules (the contract)

- `daily`, `weekly` and `everyNDays` times are sorted within each day. `weekly` days use ISO numbers: 1 is Monday, 7 is Sunday. `everyNDays` counts from the schedule's start date, not from the start of the query.
- `interval` counts real elapsed time: across a daylight saving change the wall clock time shifts by an hour.
- When clocks go forward, a time that doesn't exist moves forward by the length of the gap (02:30 → 03:30). If two times land on the same moment because of this, the dose counts once.
- When clocks go back, the first of a time that happens twice is used.
- `asNeeded` produces no planned doses.
- With `shiftOnLateDose` on in an `interval` rule, each dose taken sets the next one from the moment it was taken. A dose taken more than one interval early can't move the plan backwards, so it is ignored. Fixed-time rules (`daily`, `weekly`, `everyNDays`) and intervals with `shiftOnLateDose` off don't look at when doses were taken.
- With `maxDosesPerDay` in an `interval` rule, the plan starts again each day at `firstDoseAt`, with at most that many doses a day, `everyHours` real hours apart. The last dose comes before the next day's first. A dose past midnight falls on the next day and shows up even when only that day is asked for. Since the daily count fixes the plan, `shiftOnLateDose` must be off. The interval can't be longer than 24 hours, and the count can't exceed `24 / everyHours`. This way "every 8 hours, 2 doses a day" leaves out the night dose.

## Medications taken when needed

`as-needed/*.json` tests the state of a medication taken when needed at a given moment:

```json
{
  "description": "Parol taken at 08:00 and 13:20, at 16:00: 19:20 at the earliest",
  "rule": { "kind": "asNeeded", "minHoursBetween": 6, "maxPerDay": 4 },
  "takenAt": ["2026-12-01T08:00:00+03:00", "2026-12-01T13:20:00+03:00"],
  "now": "2026-12-01T16:00:00+03:00",
  "expected": {
    "lastTakenAt": "2026-12-01T13:20:00+03:00",
    "nextAllowedAt": "2026-12-01T19:20:00+03:00",
    "takenInLast24Hours": 2,
    "canTakeNow": false
  }
}
```

- `minHoursBetween` and `maxPerDay` are optional. A limit that wasn't entered is left out of the rule and doesn't apply; `{ "kind": "asNeeded" }` is a rule without limits.
- `lastTakenAt`: the last dose before `now` or exactly at `now`.
- `takenInLast24Hours`: the number of doses in (`now` − 24 hours, `now`]. A dose exactly 24 hours earlier no longer counts.
- `nextAllowedAt`: the first moment from `now` on that meets the limits entered. The first limit is at least `minHoursBetween` hours after the last dose. The second is at most `maxPerDay` doses in the 24 hours up to and including that moment. If that moment is `now` itself, the value is `null`. With no limits at all it is always `null`.
- `canTakeNow`: with limits entered, `true` when `nextAllowedAt` is `null` and `false` otherwise. With no limits it is `null`: there is nothing to measure against, so the app shouldn't say "you can take it".

## Generating the expected values

The expected values don't come from the engines under test. `oracle/schedules.py` and `oracle/as_needed.py` use Python's `zoneinfo`. `as_needed.py` tries the definition minute by minute instead of using the engines' closed formula, so the two sides reach the same result by different routes.

To add a case, add a line to the script's `CASES` list and run the script from the repository root:

```sh
python3 -I fixtures/oracle/schedules.py fixtures/schedules
python3 -I fixtures/oracle/as_needed.py fixtures/as-needed
```

Existing files come out byte for byte the same. A file whose content changes means the contract changed; if that wasn't intended, stop and find out why. Never copy expected values from an engine's output.

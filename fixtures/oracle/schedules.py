#!/usr/bin/env python3
"""
Independent oracle for /fixtures/schedules: computes the expected dose times with Python's zoneinfo,
not with any of the engines under test.

    python3 -I fixtures/oracle/schedules.py fixtures/schedules

Add a case to CASES and run the script again; existing files come out byte for byte the same.
The rules it follows are the contract in fixtures/README.md.
"""
import json
import sys
from datetime import date, datetime, time, timedelta, timezone
from zoneinfo import ZoneInfo

IST, BER = "Europe/Istanbul", "Europe/Berlin"
EVERY_12 = {"kind": "interval", "everyHours": 12, "firstDoseAt": "08:00", "shiftOnLateDose": True}
EVERY_12_FIXED = {"kind": "interval", "everyHours": 12, "firstDoseAt": "08:00", "shiftOnLateDose": False}


def late(planned, taken):
    return {"scheduledFor": planned, "takenAt": taken}


# name, description, time zone, start, end, rule, from, to, taken (optional)
CASES = [
    ("daily-two-times", "Every day at 08:00 and 20:00", IST, "2026-12-01", None,
     {"kind": "daily", "times": ["20:00", "08:00"]}, "2026-12-01", "2026-12-03"),
    ("daily-start-and-end-dates", "The start and end dates narrow the queried range (both inclusive)", IST,
     "2026-12-03", "2026-12-04", {"kind": "daily", "times": ["09:00"]}, "2026-12-01", "2026-12-06"),
    ("weekly-monday-wednesday-friday", "Monday, Wednesday and Friday at 09:00 (1 = Monday)", IST, "2026-12-01", None,
     {"kind": "weekly", "weekdays": [1, 3, 5], "times": ["09:00"]}, "2026-12-01", "2026-12-07"),
    ("every-3-days", "Every 3 days at 10:00", IST, "2026-12-01", None,
     {"kind": "everyNDays", "n": 3, "times": ["10:00"]}, "2026-12-01", "2026-12-10"),
    ("every-3-days-counts-from-start-date", "Every 3 days counts from the schedule's start, not the query's", IST,
     "2026-12-01", None, {"kind": "everyNDays", "n": 3, "times": ["10:00"]}, "2026-12-05", "2026-12-12"),
    ("interval-every-8-hours", "Every 8 hours, first dose at 07:00; doses run past midnight", IST, "2026-12-01", None,
     {"kind": "interval", "everyHours": 8, "firstDoseAt": "07:00", "shiftOnLateDose": True}, "2026-12-01", "2026-12-02"),
    ("interval-daily-limit-two", "Every 8 hours, 2 doses a day: no night dose is planned", IST, "2026-12-01", None,
     {"kind": "interval", "everyHours": 8, "firstDoseAt": "12:00", "shiftOnLateDose": False,
      "maxDosesPerDay": 2}, "2026-12-01", "2026-12-02"),
    ("interval-daily-limit-keeps-night-dose", "Every 8 hours, 3 doses a day: the 04:00 dose is planned too", IST,
     "2026-12-01", None, {"kind": "interval", "everyHours": 8, "firstDoseAt": "12:00", "shiftOnLateDose": False,
                          "maxDosesPerDay": 3}, "2026-12-01", "2026-12-02"),
    ("interval-daily-limit-night-dose-on-the-next-day",
     "Every 8 hours, 3 doses a day: the 04:00 dose of the day before's plan shows up even when only that day is asked for", IST,
     "2026-12-01", None, {"kind": "interval", "everyHours": 8, "firstDoseAt": "12:00", "shiftOnLateDose": False,
                          "maxDosesPerDay": 3}, "2026-12-02", "2026-12-02"),
    ("interval-window-after-start", "Every 12 hours; the query starts days after the schedule", IST, "2026-12-01", None,
     EVERY_12_FIXED, "2026-12-05", "2026-12-05"),
    ("as-needed-has-no-planned-doses", "A medication taken when needed has no planned doses", IST, "2026-12-01", None,
     {"kind": "asNeeded", "minHoursBetween": 6, "maxPerDay": 4}, "2026-12-01", "2026-12-07"),
    ("dst-gap-moves-forward", "02:30 doesn't exist when clocks go forward, so it moves to 03:30", BER, "2026-03-27", None,
     {"kind": "daily", "times": ["02:30"]}, "2026-03-28", "2026-03-30"),
    ("dst-gap-two-times-become-one", "On the night clocks go forward, 02:30 and 03:30 are the same moment; the dose counts once", BER,
     "2026-03-29", None, {"kind": "daily", "times": ["02:30", "03:30"]}, "2026-03-29", "2026-03-29"),
    ("dst-overlap-takes-first", "02:30 happens twice when clocks go back; the first one is used", BER, "2026-10-01", None,
     {"kind": "daily", "times": ["02:30"]}, "2026-10-24", "2026-10-26"),
    ("interval-across-dst-is-exact", "An interval is real elapsed time; when clocks go forward the clock time moves an hour ahead", BER,
     "2026-03-28", None, EVERY_12_FIXED, "2026-03-28", "2026-03-29"),
    ("interval-late-dose-moves-the-next", "Every 12 hours: the 08:00 dose taken at 10:00 makes the next one 22:00", IST,
     "2026-12-01", None, EVERY_12, "2026-12-01", "2026-12-02",
     [late("2026-12-01T08:00:00+03:00", "2026-12-01T10:00:00+03:00")]),
    ("interval-each-late-dose-moves-the-rest", "Each late dose moves the ones after it", IST, "2026-12-01", None,
     EVERY_12, "2026-12-01", "2026-12-02",
     [late("2026-12-01T08:00:00+03:00", "2026-12-01T10:00:00+03:00"),
      late("2026-12-01T22:00:00+03:00", "2026-12-01T23:30:00+03:00")]),
    ("interval-early-dose-moves-the-next-earlier", "A dose taken early moves the next one earlier too", IST, "2026-12-01", None,
     EVERY_12, "2026-12-01", "2026-12-02", [late("2026-12-01T08:00:00+03:00", "2026-12-01T07:00:00+03:00")]),
    ("interval-dose-taken-too-early-is-ignored", "A dose taken more than one interval early can't move the plan backwards", IST,
     "2026-12-01", None, EVERY_12, "2026-12-01", "2026-12-02",
     [late("2026-12-01T20:00:00+03:00", "2026-12-01T07:00:00+03:00")]),
    ("interval-shift-carries-into-later-days", "The shift carries into the following days", IST, "2026-12-01", None,
     EVERY_12, "2026-12-03", "2026-12-03", [late("2026-12-01T08:00:00+03:00", "2026-12-01T10:00:00+03:00")]),
    ("interval-without-shift-ignores-taken-times", "With shiftOnLateDose off the plan doesn't move", IST, "2026-12-01", None,
     EVERY_12_FIXED, "2026-12-01", "2026-12-02", [late("2026-12-01T08:00:00+03:00", "2026-12-01T10:00:00+03:00")]),
    ("daily-ignores-taken-times", "With fixed times, a late dose doesn't move the next one", IST, "2026-12-01", None,
     {"kind": "daily", "times": ["08:00", "20:00"]}, "2026-12-01", "2026-12-02",
     [late("2026-12-01T08:00:00+03:00", "2026-12-01T10:00:00+03:00")]),
]


def resolve(day, clock, tz):
    # fold=0 and a round trip through UTC: a skipped time moves forward by the gap, a repeated one is taken first.
    return datetime.combine(day, clock, tzinfo=tz).astimezone(timezone.utc).astimezone(tz)


def days(first, last):
    while first <= last:
        yield first
        first += timedelta(days=1)


def expand(tz_name, start, end, rule, first_day, last_day, taken):
    tz = ZoneInfo(tz_name)
    first, last = max(first_day, start), (min(last_day, end) if end else last_day)
    if first > last or rule["kind"] == "asNeeded":
        return []

    if rule["kind"] == "interval":
        step = timedelta(hours=rule["everyHours"])
        at = resolve(start, time.fromisoformat(rule["firstDoseAt"]), tz).astimezone(timezone.utc)
        window_start = resolve(first, time(0), tz).astimezone(timezone.utc)
        window_end = resolve(last + timedelta(days=1), time(0), tz).astimezone(timezone.utc)
        max_doses = rule.get("maxDosesPerDay")
        if max_doses:
            # The plan starts again at firstDoseAt every day and stops after the daily limit. The day before the
            # window is planned too, because its last doses can fall after midnight.
            doses = []
            day = max(first - timedelta(days=1), start)
            while day <= last:
                cycle_start = resolve(day, time.fromisoformat(rule["firstDoseAt"]), tz).astimezone(timezone.utc)
                for i in range(max_doses):
                    dose = cycle_start + step * i
                    if dose >= window_end:
                        break
                    if dose >= window_start:
                        doses.append(dose.astimezone(tz))
                day += timedelta(days=1)
            return doses
        shifts = rule.get("shiftOnLateDose") and taken
        doses = []
        while at < window_end:
            if at >= window_start:
                doses.append(at.astimezone(tz))
            following = (taken.get(at, at) if shifts else at) + step
            at = following if following > at else at + step  # a dose taken over an interval early is ignored
        return doses

    clocks = sorted(time.fromisoformat(t) for t in rule["times"])
    doses = []
    for day in days(first, last):
        if rule["kind"] == "weekly" and day.isoweekday() not in rule["weekdays"]:
            continue
        if rule["kind"] == "everyNDays" and (day - start).days % rule["n"] != 0:
            continue
        seen = set()
        for clock in clocks:
            dose = resolve(day, clock, tz)
            if dose.astimezone(timezone.utc) not in seen:
                seen.add(dose.astimezone(timezone.utc))
                doses.append(dose)
    return doses


def utc(text):
    return datetime.fromisoformat(text).astimezone(timezone.utc)


def main(folder):
    for name, description, tz, start, end, rule, first, last, *rest in CASES:
        taken = rest[0] if rest else None
        taken_at = {utc(t["scheduledFor"]): utc(t["takenAt"]) for t in taken} if taken else None
        doses = expand(tz, date.fromisoformat(start), date.fromisoformat(end) if end else None, rule,
                       date.fromisoformat(first), date.fromisoformat(last), taken_at)
        fixture = {"description": description, "timeZone": tz,
                   "schedule": {"startDate": start, "endDate": end, "rule": rule},
                   "from": first, "to": last}
        if taken:
            fixture["taken"] = taken
        fixture["expected"] = [dose.isoformat() for dose in doses]
        with open(f"{folder}/{name}.json", "w", encoding="utf-8") as f:
            json.dump(fixture, f, ensure_ascii=False, indent=2)
            f.write("\n")
    print(f"{len(CASES)} files written to {folder}")


if __name__ == "__main__":
    main(sys.argv[1])

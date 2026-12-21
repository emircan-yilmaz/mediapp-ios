#!/usr/bin/env python3
"""
Independent oracle for /fixtures/as-needed: where a medication taken when needed stands at a moment.

    python3 -I fixtures/oracle/as_needed.py fixtures/as-needed

The engines use a closed formula. This script instead tries every minute from "now" on and returns the
first one that satisfies the definition, so the two are worked out in different ways.

Definition (the contract in fixtures/README.md):
- lastTakenAt: the latest dose at or before now.
- takenInLast24Hours: doses in (now - 24 h, now].
- nextAllowedAt: the first moment T >= now with T >= lastTakenAt + minHoursBetween and at most
  maxPerDay - 1 doses in (T - 24 h, T]; null when that moment is now. Both limits are optional,
  and a limit left out of the rule is not checked.
- canTakeNow: null when the rule has no limits at all, otherwise whether nextAllowedAt is null.
"""
import json
import sys
from datetime import datetime, timedelta

DAY = timedelta(hours=24)
RULE_6_4 = {"kind": "asNeeded", "minHoursBetween": 6, "maxPerDay": 4}
RULE_4_4 = {"kind": "asNeeded", "minHoursBetween": 4, "maxPerDay": 4}
FOUR_DOSES = ["2026-12-01T00:30:00+03:00", "2026-12-01T05:00:00+03:00",
              "2026-12-01T09:30:00+03:00", "2026-12-01T14:00:00+03:00"]

# name, description, rule, taken at, now
CASES = [
    ("never-taken", "A medication never taken can be taken right away", RULE_6_4, [], "2026-12-01T16:00:00+03:00"),
    ("too-soon-after-the-last-dose", "Parol taken at 08:00 and 13:20, at 16:00: 19:20 at the earliest", RULE_6_4,
     ["2026-12-01T08:00:00+03:00", "2026-12-01T13:20:00+03:00"], "2026-12-01T16:00:00+03:00"),
    ("free-again-after-the-gap", "Can be taken again once the gap has passed", RULE_6_4,
     ["2026-12-01T08:00:00+03:00", "2026-12-01T13:20:00+03:00"], "2026-12-01T19:30:00+03:00"),
    ("limit-reached-in-24-hours", "With 4 doses in 24 hours, the next waits until the oldest leaves the 24 hours",
     RULE_4_4, FOUR_DOSES, "2026-12-01T18:30:00+03:00"),
    ("old-doses-leave-the-24-hours", "A dose older than 24 hours doesn't count", RULE_4_4, FOUR_DOSES, "2026-12-02T01:00:00+03:00"),
    ("gap-and-limit-together", "With both a gap and a daily limit, the later of the two applies", {"kind": "asNeeded", "minHoursBetween": 6, "maxPerDay": 2},
     ["2026-12-01T08:00:00+03:00", "2026-12-01T15:00:00+03:00"], "2026-12-01T16:00:00+03:00"),
    ("a-dose-exactly-24-hours-ago-no-longer-counts", "A dose exactly 24 hours ago no longer counts",
     {"kind": "asNeeded", "minHoursBetween": 1, "maxPerDay": 1}, ["2026-12-01T08:00:00+03:00"], "2026-12-02T08:00:00+03:00"),
    ("no-limits-only-counts", "No limits entered: only the last dose and the count in the last 24 hours, never 'you can take it'",
     {"kind": "asNeeded"}, ["2026-12-01T08:00:00+03:00", "2026-12-01T13:20:00+03:00"], "2026-12-01T16:00:00+03:00"),
    ("only-the-gap-applies", "Only the gap between doses entered: the count in 24 hours doesn't matter",
     {"kind": "asNeeded", "minHoursBetween": 4}, FOUR_DOSES, "2026-12-01T18:30:00+03:00"),
    ("only-the-daily-limit-applies", "Only the 24-hour limit entered: once it is reached, the next waits until the oldest dose leaves",
     {"kind": "asNeeded", "maxPerDay": 4}, FOUR_DOSES, "2026-12-01T15:00:00+03:00"),
]


def in_window(doses, end):
    return [dose for dose in doses if end - DAY < dose <= end]


def status(rule, taken, now):
    past = sorted(dose for dose in taken if dose <= now)
    last = past[-1] if past else None
    hours = rule.get("minHoursBetween")
    limit = rule.get("maxPerDay")

    def fits(moment):
        if hours is not None and last is not None and moment < last + timedelta(hours=hours):
            return False
        return limit is None or len(in_window(past, moment)) <= limit - 1

    moment = now
    while not fits(moment):
        moment += timedelta(minutes=1)
    following = moment if moment > now else None
    can_take_now = None if hours is None and limit is None else following is None
    return last, following, len(in_window(past, now)), can_take_now


def main(folder):
    for name, description, rule, taken, now in CASES:
        moment = datetime.fromisoformat(now)
        last, following, count, can_take_now = status(rule, [datetime.fromisoformat(t) for t in taken], moment)
        zone = moment.tzinfo
        fixture = {"description": description, "rule": rule, "takenAt": taken, "now": now,
                   "expected": {"lastTakenAt": last.astimezone(zone).isoformat() if last else None,
                                "nextAllowedAt": following.astimezone(zone).isoformat() if following else None,
                                "takenInLast24Hours": count,
                                "canTakeNow": can_take_now}}
        with open(f"{folder}/{name}.json", "w", encoding="utf-8") as f:
            json.dump(fixture, f, ensure_ascii=False, indent=2)
            f.write("\n")
        print(f"{name}: last {fixture['expected']['lastTakenAt']}, next {fixture['expected']['nextAllowedAt']}, "
              f"24h {count}, can take now {can_take_now}")


if __name__ == "__main__":
    main(sys.argv[1])

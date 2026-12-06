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
    ("daily-two-times", "Her gün 08:00 ve 20:00", IST, "2026-12-01", None,
     {"kind": "daily", "times": ["20:00", "08:00"]}, "2026-12-01", "2026-12-03"),
    ("daily-start-and-end-dates", "Başlangıç ve bitiş tarihi sorgu aralığını daraltır (ikisi de dahil)", IST,
     "2026-12-03", "2026-12-04", {"kind": "daily", "times": ["09:00"]}, "2026-12-01", "2026-12-06"),
    ("weekly-monday-wednesday-friday", "Pazartesi, çarşamba, cuma 09:00 (1 = pazartesi)", IST, "2026-12-01", None,
     {"kind": "weekly", "weekdays": [1, 3, 5], "times": ["09:00"]}, "2026-12-01", "2026-12-07"),
    ("every-3-days", "Üç günde bir 10:00", IST, "2026-12-01", None,
     {"kind": "everyNDays", "n": 3, "times": ["10:00"]}, "2026-12-01", "2026-12-10"),
    ("every-3-days-counts-from-start-date", "Üç günlük sayım sorgunun değil zamanlamanın başlangıcından yapılır", IST,
     "2026-12-01", None, {"kind": "everyNDays", "n": 3, "times": ["10:00"]}, "2026-12-05", "2026-12-12"),
    ("interval-every-8-hours", "8 saatte bir, ilk doz 07:00; doz gece yarısını geçer", IST, "2026-12-01", None,
     {"kind": "interval", "everyHours": 8, "firstDoseAt": "07:00", "shiftOnLateDose": True}, "2026-12-01", "2026-12-02"),
    ("interval-daily-limit-two", "8 saatte bir, günde 2 doz: gece dozu planlanmaz", IST, "2026-12-01", None,
     {"kind": "interval", "everyHours": 8, "firstDoseAt": "12:00", "shiftOnLateDose": False,
      "maxDosesPerDay": 2}, "2026-12-01", "2026-12-02"),
    ("interval-daily-limit-keeps-night-dose", "8 saatte bir, günde 3 doz: 04:00 dozu da planlanır", IST,
     "2026-12-01", None, {"kind": "interval", "everyHours": 8, "firstDoseAt": "12:00", "shiftOnLateDose": False,
                          "maxDosesPerDay": 3}, "2026-12-01", "2026-12-02"),
    ("interval-daily-limit-night-dose-on-the-next-day",
     "8 saatte bir, günde 3 doz: önceki günün planındaki 04:00 dozu yalnızca o gün sorulunca da çıkar", IST,
     "2026-12-01", None, {"kind": "interval", "everyHours": 8, "firstDoseAt": "12:00", "shiftOnLateDose": False,
                          "maxDosesPerDay": 3}, "2026-12-02", "2026-12-02"),
    ("interval-window-after-start", "12 saatte bir; sorgu başlangıçtan günler sonra", IST, "2026-12-01", None,
     EVERY_12_FIXED, "2026-12-05", "2026-12-05"),
    ("as-needed-has-no-planned-doses", "Gerektiğinde alınan ilacın planlı dozu yok", IST, "2026-12-01", None,
     {"kind": "asNeeded", "minHoursBetween": 6, "maxPerDay": 4}, "2026-12-01", "2026-12-07"),
    ("dst-gap-moves-forward", "Yaz saatine geçişte olmayan 02:30, 03:30'a kayar", BER, "2026-03-27", None,
     {"kind": "daily", "times": ["02:30"]}, "2026-03-28", "2026-03-30"),
    ("dst-gap-two-times-become-one", "Geçiş gecesi 02:30 ile 03:30 aynı ana düşer; doz bir kez sayılır", BER,
     "2026-03-29", None, {"kind": "daily", "times": ["02:30", "03:30"]}, "2026-03-29", "2026-03-29"),
    ("dst-overlap-takes-first", "Kış saatine dönüşte iki kez yaşanan 02:30'un ilki alınır", BER, "2026-10-01", None,
     {"kind": "daily", "times": ["02:30"]}, "2026-10-24", "2026-10-26"),
    ("interval-across-dst-is-exact", "Saat aralığı gerçek geçen süredir; yaz saatinde saat bir ileri kayar", BER,
     "2026-03-28", None, EVERY_12_FIXED, "2026-03-28", "2026-03-29"),
    ("interval-late-dose-moves-the-next", "12 saatte bir: 08:00 dozu 10:00'da alınınca sıradaki 22:00 olur", IST,
     "2026-12-01", None, EVERY_12, "2026-12-01", "2026-12-02",
     [late("2026-12-01T08:00:00+03:00", "2026-12-01T10:00:00+03:00")]),
    ("interval-each-late-dose-moves-the-rest", "Her geç doz kendinden sonrakileri kaydırır", IST, "2026-12-01", None,
     EVERY_12, "2026-12-01", "2026-12-02",
     [late("2026-12-01T08:00:00+03:00", "2026-12-01T10:00:00+03:00"),
      late("2026-12-01T22:00:00+03:00", "2026-12-01T23:30:00+03:00")]),
    ("interval-early-dose-moves-the-next-earlier", "Erken alınan doz da sonrakini öne çeker", IST, "2026-12-01", None,
     EVERY_12, "2026-12-01", "2026-12-02", [late("2026-12-01T08:00:00+03:00", "2026-12-01T07:00:00+03:00")]),
    ("interval-dose-taken-too-early-is-ignored", "Bir aralıktan fazla erken alınan doz planı geriye götüremez", IST,
     "2026-12-01", None, EVERY_12, "2026-12-01", "2026-12-02",
     [late("2026-12-01T20:00:00+03:00", "2026-12-01T07:00:00+03:00")]),
    ("interval-shift-carries-into-later-days", "Kayma sonraki günlere de taşınır", IST, "2026-12-01", None,
     EVERY_12, "2026-12-03", "2026-12-03", [late("2026-12-01T08:00:00+03:00", "2026-12-01T10:00:00+03:00")]),
    ("interval-without-shift-ignores-taken-times", "shiftOnLateDose kapalıysa plan kaymaz", IST, "2026-12-01", None,
     EVERY_12_FIXED, "2026-12-01", "2026-12-02", [late("2026-12-01T08:00:00+03:00", "2026-12-01T10:00:00+03:00")]),
    ("daily-ignores-taken-times", "Saati sabit kurallarda geç alınan doz sonrakini kaydırmaz", IST, "2026-12-01", None,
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

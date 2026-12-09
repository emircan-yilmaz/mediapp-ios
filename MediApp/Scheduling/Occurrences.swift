import Foundation

nonisolated extension ScheduleRule {
    // takenAt maps a planned instant to when it was taken. Only shifting interval rules use it.
    func occurrences(
        startDate: LocalDate,
        endDate: LocalDate?,
        zone: TimeZone,
        from: LocalDate,
        to: LocalDate,
        takenAt: [Date: Date] = [:]
    ) -> [Date] {
        let first = max(from, startDate)
        let last = endDate.map { min(to, $0) } ?? to
        guard first <= last else { return [] }
        let days = sequence(first: first) { $0.adding(days: 1) }.prefix { $0 <= last }

        switch self {
        case .daily(let rule):
            return atTimes(days, rule.times, zone)
        case .weekly(let rule):
            return atTimes(days.filter { rule.weekdays.contains($0.isoWeekday) }, rule.times, zone)
        case .everyNDays(let rule):
            return atTimes(days.filter { startDate.days(to: $0) % rule.n == 0 }, rule.times, zone)
        case .interval(let rule):
            return every(rule, startDate: startDate, days: days, zone: zone, takenAt: takenAt)
        case .asNeeded:
            return []
        }
    }

    private func atTimes(_ days: [LocalDate], _ times: [LocalTime], _ zone: TimeZone) -> [Date] {
        let sorted = times.sorted()
        return days.flatMap { day in
            // Two times in a DST gap can land on the same instant.
            var seen = Set<Date>()
            return sorted.map { day.at($0, in: zone) }.filter { seen.insert($0).inserted }
        }
    }

    private func every(
        _ rule: Interval,
        startDate: LocalDate,
        days: [LocalDate],
        zone: TimeZone,
        takenAt: [Date: Date]
    ) -> [Date] {
        // Real elapsed time, so across DST the clock times move by an hour.
        let step = TimeInterval(rule.everyHours * 3600)
        let windowStart = days.first!.startOfDay(in: zone)
        let windowEnd = days.last!.adding(days: 1).startOfDay(in: zone)

        // A daily limit restarts at firstDoseAt each day. The day before can spill past midnight.
        if let maxDoses = rule.maxDosesPerDay {
            let dayBefore = days.first!.adding(days: -1)
            return ((dayBefore >= startDate ? [dayBefore] : []) + days).flatMap { day in
                let cycleStart = day.at(rule.firstDoseAt, in: zone)
                return (0..<maxDoses)
                    .map { cycleStart + Double($0) * step }
                    .filter { $0 >= windowStart && $0 < windowEnd }
            }
        }

        let start = startDate.at(rule.firstDoseAt, in: zone)
        if rule.shiftOnLateDose && !takenAt.isEmpty {
            var result: [Date] = []
            var at = start
            while at < windowEnd {
                if at >= windowStart { result.append(at) }
                let next = (takenAt[at] ?? at) + step
                // Taken over an interval early would move the plan backwards, so ignore it.
                at = next > at ? next : at + step
            }
            return result
        }

        let skipped = max(0, (windowStart.timeIntervalSince(start) / step).rounded(.up))
        return Array(stride(from: start + skipped * step, to: windowEnd, by: step))
    }
}

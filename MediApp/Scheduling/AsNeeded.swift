import Foundation

nonisolated struct AsNeededStatus: Hashable {
    let lastTakenAt: Date?
    // nil when a dose fits now, or when no limit was entered.
    let nextAllowedAt: Date?
    let takenInLast24Hours: Int
    // nil without limits. The app must not say a dose is fine.
    let canTakeNow: Bool?
}

nonisolated extension ScheduleRule.AsNeeded {
    func status(at now: Date, takenAt: [Date]) -> AsNeededStatus {
        let window: TimeInterval = 24 * 3600
        let past = takenAt.filter { $0 <= now }.sorted()
        let inLast24Hours = past.count(where: { $0 > now - window })

        var earliest = now
        if let last = past.last, let minHoursBetween {
            earliest = max(earliest, last + TimeInterval(minHoursBetween * 3600))
        }
        // At the limit, wait until the oldest counted dose leaves the 24 hours.
        if let maxPerDay, inLast24Hours >= maxPerDay {
            earliest = max(earliest, past[past.count - maxPerDay] + window)
        }

        let next = earliest > now ? earliest : nil
        let canTakeNow: Bool? = if minHoursBetween == nil && maxPerDay == nil { nil } else { next == nil }
        return AsNeededStatus(
            lastTakenAt: past.last,
            nextAllowedAt: next,
            takenInLast24Hours: inLast24Hours,
            canTakeNow: canTakeNow
        )
    }
}

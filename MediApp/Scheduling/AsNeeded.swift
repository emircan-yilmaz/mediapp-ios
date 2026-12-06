import Foundation

/// Where a medication taken when needed stands: "last dose 2 h 40 min ago, next at 19:20, 2 of 4".
nonisolated struct AsNeededStatus: Hashable {
    /// The latest dose at or before the moment asked about.
    let lastTakenAt: Date?
    /// When the next dose first fits the limits that were entered; nil when it fits right away, and always nil when no
    /// limit was entered.
    let nextAllowedAt: Date?
    /// Doses in the 24 hours up to the moment asked about.
    let takenInLast24Hours: Int
    /// Whether a dose now stays within the limits. Nil when no limit was entered: then there is nothing to check a dose
    /// against, and the app must not say that one is fine.
    let canTakeNow: Bool?
}

nonisolated extension ScheduleRule.AsNeeded {
    /// The status at `now`. A next dose has to come at least minHoursBetween after the last one, and the 24 hours up to
    /// it may hold at most maxPerDay doses, itself included. Only the limits the user entered apply; nothing here
    /// recommends a dose. The backend's counterpart is MediApp.Scheduling/AsNeeded.cs.
    func status(at now: Date, takenAt: [Date]) -> AsNeededStatus {
        let window: TimeInterval = 24 * 3600
        let past = takenAt.filter { $0 <= now }.sorted()
        let inLast24Hours = past.count(where: { $0 > now - window })

        var earliest = now
        if let last = past.last, let minHoursBetween {
            earliest = max(earliest, last + TimeInterval(minHoursBetween * 3600))
        }
        // With the limit reached, wait until the dose that would make one too many leaves the 24 hours.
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

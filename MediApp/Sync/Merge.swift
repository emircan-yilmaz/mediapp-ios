import Foundation

// The pulled copy wins unless the phone has an unsent deletion or a newer unsent edit; a pulled deletion always wins.
nonisolated func keepsLocal(updatedAt: Date, serverUpdatedAt: Date?, deletedAt: Date?, pulledUpdatedAt: Date, pulledDeletedAt: Date?) -> Bool {
    serverUpdatedAt?.milliseconds != updatedAt.milliseconds && pulledDeletedAt == nil
        && (deletedAt != nil || updatedAt.milliseconds > pulledUpdatedAt.milliseconds)
}

// A plan changed on two phones leaves two open versions: the newest holds from its start, older ones end before it.
nonisolated func tidyPlans(_ schedules: [Schedule], now: Date) -> [Schedule] {
    Dictionary(grouping: schedules.filter { $0.deletedAt == nil }, by: \.medicationId).values.flatMap { versions in
        var newerStart: LocalDate?
        return versions
            .sorted { ($0.createdAt.milliseconds, $0.id) > ($1.createdAt.milliseconds, $1.id) }
            .compactMap { schedule -> Schedule? in
                let limit = newerStart
                newerStart = min(limit ?? schedule.startDate, schedule.startDate)
                guard let limit else { return nil }
                var changed = schedule
                if schedule.startDate >= limit {
                    changed.deletedAt = now
                } else if schedule.endDate.map({ $0 >= limit }) ?? true {
                    changed.endDate = limit.adding(days: -1)
                } else {
                    return nil
                }
                changed.updatedAt = now
                return changed
            }
    }
}

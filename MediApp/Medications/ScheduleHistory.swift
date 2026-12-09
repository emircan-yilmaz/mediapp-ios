import Foundation

/// The clock times of `schedule`'s doses on `day` that have a taken or skipped answer, in time order.
nonisolated func answeredTimes(
    of schedule: Schedule, on day: LocalDate, events: [DoseEvent], zone: TimeZone
) -> [LocalTime] {
    answeredDoses(of: schedule, events).filter { LocalDate($0, in: zone) == day }.map { LocalTime($0, in: zone) }
}

/// The days the newest version `schedule` can start on without moving a day that has an answer from one plan to the
/// other. Later than its first answered day would give that day to `previous`; earlier than `previous`'s last
/// answered day would take that day from it, since `previous` ends the day before. nil leaves that side open.
nonisolated func startRange(
    of schedule: Schedule, previous: Schedule?, events: [DoseEvent], zone: TimeZone
) -> (from: LocalDate?, through: LocalDate?) {
    func days(_ s: Schedule) -> [LocalDate] {
        answeredDoses(of: s, events).map { LocalDate($0, in: zone) }
    }
    let through = days(schedule).first { $0 >= schedule.startDate }
    guard let previous else { return (nil, through) }
    // A version starts after the previous one's first day, which keeps at least that day.
    let lastAnswered = days(previous).last { $0 < schedule.startDate } ?? previous.startDate
    return (max(previous.startDate, lastAnswered).adding(days: 1), through)
}

/// The planned moments of `schedule`'s doses whose current answer is taken or skipped, in time order.
nonisolated private func answeredDoses(of schedule: Schedule, _ events: [DoseEvent]) -> [Date] {
    latestAnswers(events)
        .compactMap { key, event in key.scheduleId == schedule.id && event.action != .undone ? key.at : nil }
        .sorted()
}

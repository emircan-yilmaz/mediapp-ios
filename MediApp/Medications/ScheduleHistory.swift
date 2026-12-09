import Foundation

nonisolated func answeredTimes(
    of schedule: Schedule, on day: LocalDate, events: [DoseEvent], zone: TimeZone
) -> [LocalTime] {
    answeredDoses(of: schedule, events).filter { LocalDate($0, in: zone) == day }.map { LocalTime($0, in: zone) }
}

// Start days that keep every answered day on its own plan. nil means open on that side.
nonisolated func startRange(
    of schedule: Schedule, previous: Schedule?, events: [DoseEvent], zone: TimeZone
) -> (from: LocalDate?, through: LocalDate?) {
    func days(_ s: Schedule) -> [LocalDate] {
        answeredDoses(of: s, events).map { LocalDate($0, in: zone) }
    }
    let through = days(schedule).first { $0 >= schedule.startDate }
    guard let previous else { return (nil, through) }
    // The previous version keeps at least its first day.
    let lastAnswered = days(previous).last { $0 < schedule.startDate } ?? previous.startDate
    return (max(previous.startDate, lastAnswered).adding(days: 1), through)
}

nonisolated private func answeredDoses(of schedule: Schedule, _ events: [DoseEvent]) -> [Date] {
    latestAnswers(events)
        .compactMap { key, event in key.scheduleId == schedule.id && event.action != .undone ? key.at : nil }
        .sorted()
}

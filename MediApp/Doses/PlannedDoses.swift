import Foundation

/// Names a planned dose: its schedule and its moment. The schedule is part of it so that two medications planned
/// for the same minute stay apart.
nonisolated struct DoseKey: Hashable {
    let scheduleId: String
    let at: Date
}

/// One planned dose of a schedule.
nonisolated struct Dose: Equatable, Identifiable {
    let schedule: Schedule
    let at: Date

    var id: DoseKey {
        DoseKey(scheduleId: schedule.id, at: at)
    }
}

/// How a planned dose stands at the moment asked about. Mirrors the backend calendar's statuses.
nonisolated enum DoseStatus {
    case upcoming, unmarked, taken, skipped
}

/// A planned dose, with its medication and the answer given to it, if any.
nonisolated struct PlannedDose: Equatable, Identifiable {
    let medication: Medication
    let dose: Dose
    let status: DoseStatus
    /// When it was taken, if it was.
    let takenAt: Date?

    var id: DoseKey {
        dose.id
    }
}

/// The planned doses from `from` to `to` (both days in `zone`) in time order, with their state at `now`. Archived
/// medications are left out, like their doses; the backend calendar does the same.
nonisolated func plannedDoses(
    from: LocalDate,
    to: LocalDate,
    medications: [Medication],
    schedules: [Schedule],
    events: [DoseEvent],
    now: Date,
    zone: TimeZone
) -> [PlannedDose] {
    let active = Dictionary(uniqueKeysWithValues: medications.filter { $0.archivedAt == nil }.map { ($0.id, $0) })
    let latest = latestAnswers(events)

    return schedules.flatMap { schedule -> [PlannedDose] in
        guard let medication = active[schedule.medicationId] else { return [] }
        // When each of this schedule's doses was taken, for interval rules that move their next doses after a late
        // one. Another medication's late dose must not move this one.
        let takenAt = Dictionary(uniqueKeysWithValues: latest.compactMap { key, event in
            key.scheduleId == schedule.id && event.action == .taken ? (key.at, event.occurredAt) : nil
        })
        return schedule.rule
            .occurrences(
                startDate: schedule.startDate, endDate: schedule.endDate, zone: zone, from: from, to: to,
                takenAt: takenAt
            )
            .map { at in
                let dose = Dose(schedule: schedule, at: at)
                let event = latest[dose.id]
                let status: DoseStatus = switch event?.action {
                case .taken: .taken
                case .skipped: .skipped
                default: at > now ? .upcoming : .unmarked
                }
                return PlannedDose(
                    medication: medication, dose: dose, status: status,
                    takenAt: status == .taken ? event?.occurredAt : nil
                )
            }
    }
    .sorted { ($0.dose.at, $0.medication.name) < ($1.dose.at, $1.medication.name) }
}

/// The current event of each planned dose. A dose's history is a single line, so a later event replaces an earlier
/// answer.
// shortcut: the newest event by createdAt is taken as the current one; follow previousEventId when corrections and
// undo are written.
nonisolated func latestAnswers(_ events: [DoseEvent]) -> [DoseKey: DoseEvent] {
    let answers = events.compactMap { event -> (DoseKey, DoseEvent)? in
        guard let scheduleId = event.scheduleId, let at = event.scheduledFor else { return nil }
        return (DoseKey(scheduleId: scheduleId, at: at), event)
    }
    return Dictionary(answers) { a, b in a.createdAt >= b.createdAt ? a : b }
}

/// The single state a month cell shows for a day's planned doses, nil when there are none: a dose left unmarked
/// matters most, then one still to come.
nonisolated func dayMark(_ doses: [PlannedDose]) -> DoseStatus? {
    let statuses = Set(doses.map(\.status))
    return [.unmarked, .upcoming, .taken, .skipped].first { statuses.contains($0) }
}

/// A dose taken outside the plan, such as one of a medication taken when needed.
nonisolated struct ExtraDose: Equatable, Identifiable {
    let medication: Medication
    let event: DoseEvent

    var id: String {
        event.id
    }
}

/// The doses taken outside the plan from `from` to `to` (both days in `zone`), in time order. Archived medications
/// are left out, like the backend calendar does.
nonisolated func extraDoses(
    from: LocalDate,
    to: LocalDate,
    medications: [Medication],
    events: [DoseEvent],
    zone: TimeZone
) -> [ExtraDose] {
    let active = Dictionary(uniqueKeysWithValues: medications.filter { $0.archivedAt == nil }.map { ($0.id, $0) })
    let days = from.startOfDay(in: zone)..<to.adding(days: 1).startOfDay(in: zone)
    // shortcut: every taken event is a dose; follow previousEventId when corrections and undo are written.
    return events
        .filter { $0.action == .taken && $0.scheduledFor == nil && days.contains($0.occurredAt) }
        .sorted { $0.occurredAt < $1.occurredAt }
        .compactMap { event in active[event.medicationId].map { ExtraDose(medication: $0, event: event) } }
}

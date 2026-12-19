import Foundation

nonisolated struct DoseKey: Hashable {
    let scheduleId: String
    let at: Date
}

nonisolated struct Dose: Equatable, Identifiable {
    let schedule: Schedule
    let at: Date

    var id: DoseKey {
        DoseKey(scheduleId: schedule.id, at: at)
    }
}

nonisolated enum DoseStatus {
    case upcoming, unmarked, taken, skipped

    var answered: Bool {
        self == .taken || self == .skipped
    }
}

nonisolated struct PlannedDose: Equatable, Identifiable {
    let medication: Medication
    let dose: Dose
    let status: DoseStatus
    let takenAt: Date?

    var id: DoseKey {
        dose.id
    }
}

nonisolated func plannedDoses(
    from: LocalDate,
    to: LocalDate,
    medications: [Medication],
    schedules: [Schedule],
    events: [DoseEvent],
    now: Date,
    zone: TimeZone
) -> [PlannedDose] {
    let byId = Dictionary(uniqueKeysWithValues: medications.map { ($0.id, $0) })
    let latest = latestAnswers(events)

    return schedules.flatMap { schedule -> [PlannedDose] in
        guard let medication = byId[schedule.medicationId] else { return [] }
        // Another medication's late dose must not shift this one.
        let takenAt = Dictionary(uniqueKeysWithValues: latest.compactMap { key, event in
            key.scheduleId == schedule.id && event.action == .taken ? (key.at, event.occurredAt) : nil
        })
        return schedule.rule
            .occurrences(
                startDate: schedule.startDate, endDate: schedule.endDate, zone: zone, from: from, to: to,
                takenAt: takenAt
            )
            .filter { at in medication.archivedAt.map { at < $0 } ?? true }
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

// The dose to ask about: the one picked from the list while it is unanswered, otherwise the latest unmarked one.
nonisolated func answeringDose(_ doses: [PlannedDose], selected: DoseKey?) -> PlannedDose? {
    let open = doses.filter { !$0.status.answered }
    return open.first { $0.id == selected } ?? open.last { $0.status == .unmarked }
}

// The first planned dose of each medication with none today, soonest first: a short look ahead.
nonisolated func nextDoses(
    after today: LocalDate,
    medications: [Medication],
    schedules: [Schedule],
    events: [DoseEvent],
    now: Date,
    zone: TimeZone
) -> [PlannedDose] {
    let dueToday = Set(
        plannedDoses(
            from: today, to: today, medications: medications, schedules: schedules, events: events, now: now, zone: zone
        )
        .map(\.medication.id)
    )
    var seen = Set<String>()
    // shortcut: a year ahead like the alarms (everyNDays allows up to 365 days), so a plan starting later than that
    // is left out; look from each schedule's start if such plans come up.
    return plannedDoses(
        from: today.adding(days: 1), to: today.adding(days: 366), medications: medications,
        schedules: schedules.filter { !dueToday.contains($0.medicationId) }, events: events, now: now, zone: zone
    )
    .filter { seen.insert($0.medication.id).inserted }
}

// shortcut: newest createdAt wins; follow previousEventId when corrections and undo are written.
nonisolated func latestAnswers(_ events: [DoseEvent]) -> [DoseKey: DoseEvent] {
    let answers = events.compactMap { event -> (DoseKey, DoseEvent)? in
        guard let scheduleId = event.scheduleId, let at = event.scheduledFor else { return nil }
        return (DoseKey(scheduleId: scheduleId, at: at), event)
    }
    return Dictionary(answers) { a, b in a.createdAt >= b.createdAt ? a : b }
}

nonisolated func dayMark(_ doses: [PlannedDose]) -> DoseStatus? {
    let statuses = Set(doses.map(\.status))
    return [.unmarked, .upcoming, .taken, .skipped].first { statuses.contains($0) }
}

nonisolated struct ExtraDose: Equatable, Identifiable {
    let medication: Medication
    let event: DoseEvent

    var id: String {
        event.id
    }
}

nonisolated func extraDoses(
    from: LocalDate,
    to: LocalDate,
    medications: [Medication],
    events: [DoseEvent],
    zone: TimeZone
) -> [ExtraDose] {
    let byId = Dictionary(uniqueKeysWithValues: medications.map { ($0.id, $0) })
    let days = from.startOfDay(in: zone)..<to.adding(days: 1).startOfDay(in: zone)
    // shortcut: every taken event is a dose; follow previousEventId when corrections and undo are written.
    return events
        .filter { $0.action == .taken && $0.scheduledFor == nil && days.contains($0.occurredAt) }
        .filter { event in
            guard let archivedAt = byId[event.medicationId]?.archivedAt else { return true }
            return event.occurredAt < archivedAt
        }
        .sorted { $0.occurredAt < $1.occurredAt }
        .compactMap { event in byId[event.medicationId].map { ExtraDose(medication: $0, event: event) } }
}

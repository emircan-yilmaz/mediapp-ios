import Foundation
import GRDB

/// A medication taken when needed, with the limits entered and where it stands at the moment asked about.
nonisolated struct AsNeededMedication: Equatable, Identifiable {
    let medication: Medication
    let schedule: Schedule
    let rule: ScheduleRule.AsNeeded
    let status: AsNeededStatus

    var id: String {
        schedule.id
    }
}

/// The medications taken when needed that are in use on `today`, with their state at `now`. Every dose of a
/// medication counts towards its limits, planned or not, like the backend does. Archived medications are left out.
nonisolated func asNeededMedications(
    today: LocalDate,
    medications: [Medication],
    schedules: [Schedule],
    events: [DoseEvent],
    now: Date
) -> [AsNeededMedication] {
    let active = Dictionary(uniqueKeysWithValues: medications.filter { $0.archivedAt == nil }.map { ($0.id, $0) })
    // shortcut: every taken event counts; follow previousEventId when corrections and undo are written.
    let taken = Dictionary(grouping: events.filter { $0.action == .taken }, by: \.medicationId)
    return schedules
        .compactMap { schedule -> AsNeededMedication? in
            guard case .asNeeded(let rule) = schedule.rule,
                  let medication = active[schedule.medicationId],
                  schedule.startDate <= today,
                  schedule.endDate.map({ $0 >= today }) ?? true
            else { return nil }
            let takenAt = (taken[medication.id] ?? []).map(\.occurredAt)
            return AsNeededMedication(
                medication: medication, schedule: schedule, rule: rule,
                status: rule.status(at: now, takenAt: takenAt)
            )
        }
        .sorted { ($0.medication.name, $0.schedule.startDate) < ($1.medication.name, $1.schedule.startDate) }
}

nonisolated extension AppDatabase {
    /// Records a dose of a medication taken when needed, taken now, and returns it. It is not tied to a planned time.
    func takeAsNeeded(_ item: AsNeededMedication) throws -> DoseEvent {
        let now = Date.now
        let event = DoseEvent(
            id: newId(), profileId: item.medication.profileId, medicationId: item.medication.id,
            scheduleId: item.schedule.id, scheduledFor: nil, action: .taken, occurredAt: now, source: .app,
            createdAt: now
        )
        try queue.write { try event.insert($0) }
        return event
    }
}

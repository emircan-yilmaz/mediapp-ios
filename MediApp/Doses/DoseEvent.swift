import Foundation
import GRDB

/// Mirrors the backend's dose_events table. Events are only added, never changed or removed.
nonisolated struct DoseEvent: Codable, Equatable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "dose_events"

    var id: String
    var profileId: String
    var medicationId: String
    var scheduleId: String?
    /// The planned dose this event is about; nil for a dose taken outside the plan.
    var scheduledFor: Date?
    var action: DoseAction
    /// When the dose was taken; for other actions, when it was answered.
    var occurredAt: Date
    var previousEventId: String?
    var recordedByUserId: String?
    var source: DoseEventSource
    var createdAt: Date
}

/// What was done to a dose. A correction or undo is a new event, never a change to this one. Stored with the API's
/// names ("taken").
nonisolated enum DoseAction: String, Codable {
    case taken, skipped, undone
}

/// Where the event was recorded.
nonisolated enum DoseEventSource: String, Codable {
    case app, notification, widget
}

/// The rows the dose screens and the alarms work from: the medications and schedules not deleted, and every dose
/// event.
nonisolated struct DoseTables {
    var medications: [Medication]
    var schedules: [Schedule]
    var events: [DoseEvent]

    static func fetch(_ db: Database) throws -> DoseTables {
        DoseTables(
            medications: try Medication.filter(Column("deletedAt") == nil).fetchAll(db),
            schedules: try Schedule.filter(Column("deletedAt") == nil).fetchAll(db),
            // shortcut: the whole history, since a late interval dose on an earlier day moves later ones;
            // read only the days that matter when the history grows long.
            events: try DoseEvent.fetchAll(db)
        )
    }
}

nonisolated extension AppDatabase {
    /// The rows the dose screens work from, again with every change to the tables, wherever it is made.
    func doseTables() -> AsyncValueObservation<DoseTables> {
        ValueObservation.tracking(DoseTables.fetch).values(in: queue)
    }
}

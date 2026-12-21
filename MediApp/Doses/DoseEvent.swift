import Foundation
import GRDB

// Append-only. Events are never changed or removed.
nonisolated struct DoseEvent: Codable, Equatable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "dose_events"

    var id: String
    var profileId: String
    var medicationId: String
    var scheduleId: String?
    // nil for a dose taken outside the plan.
    var scheduledFor: Date?
    var action: DoseAction
    var occurredAt: Date
    var previousEventId: String?
    var recordedByUserId: String?
    var source: DoseEventSource
    var createdAt: Date
    var synced = false
}

// Raw values are the API's names, don't rename.
nonisolated enum DoseAction: String, Codable {
    case taken, skipped, undone
}

nonisolated enum DoseEventSource: String, Codable {
    case app, notification, widget
}

nonisolated struct DoseTables {
    var medications: [Medication]
    var schedules: [Schedule]
    var events: [DoseEvent]

    static func fetch(_ db: Database) throws -> DoseTables {
        DoseTables(
            medications: try Medication.filter(Column("deletedAt") == nil).fetchAll(db),
            schedules: try Schedule.filter(Column("deletedAt") == nil).fetchAll(db),
            // shortcut: reads the whole history since a late interval dose moves later ones; limit it when it grows.
            events: try DoseEvent.fetchAll(db)
        )
    }
}

nonisolated extension AppDatabase {
    func doseTables() -> AsyncValueObservation<DoseTables> {
        ValueObservation.tracking(DoseTables.fetch).values(in: queue)
    }

    // First answer wins, so a double tap or alarm plus app is saved once.
    func answer(_ doses: [PlannedDose], _ action: DoseAction, source: DoseEventSource) throws {
        let now = Date.now
        try queue.write { db in
            for planned in doses {
                try DoseEvent(
                    id: newId(), profileId: planned.medication.profileId, medicationId: planned.medication.id,
                    scheduleId: planned.dose.schedule.id, scheduledFor: planned.dose.at, action: action,
                    occurredAt: now, source: source, createdAt: now
                )
                .insert(db, onConflict: .ignore)
            }
        }
    }
}

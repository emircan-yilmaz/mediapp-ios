import Foundation
import GRDB

nonisolated private let unsent = "serverUpdatedAt IS NULL OR serverUpdatedAt != updatedAt"

nonisolated extension AppDatabase {
    func unsentCount() -> AsyncValueObservation<Int> {
        ValueObservation.tracking { db in
            try Medication.filter(sql: unsent).fetchCount(db) + Schedule.filter(sql: unsent).fetchCount(db)
                + Appointment.filter(sql: unsent).fetchCount(db) + DoseEvent.filter(Column("synced") == false).fetchCount(db)
        }
        .values(in: queue)
    }

    func unsentRows() throws -> Push {
        try queue.read { db in
            Push(
                medications: try Medication.filter(sql: unsent).fetchAll(db),
                schedules: try Schedule.filter(sql: unsent).fetchAll(db),
                doseEvents: try DoseEvent.filter(Column("synced") == false).order(Column("createdAt")).fetchAll(db),
                appointments: try Appointment.filter(sql: unsent).fetchAll(db)
            )
        }
    }

    func hasRecords() throws -> Bool {
        try queue.read { db in
            try Medication.fetchCount(db) + Appointment.fetchCount(db) + DoseEvent.fetchCount(db) > 0
        }
    }

    func deleteAllRecords() throws {
        try queue.write { db in
            _ = try DoseEvent.deleteAll(db)
            _ = try Schedule.deleteAll(db)
            _ = try Medication.deleteAll(db)
            _ = try Appointment.deleteAll(db)
        }
    }

    // Parents first, as the foreign keys check each row; rows whose parent the phone lacks are left out.
    func apply(_ changes: Changes, profileId: String, now: Date) throws {
        try queue.write { db in
            let medications = Dictionary(uniqueKeysWithValues: try Medication.fetchAll(db).map { ($0.id, $0) })
            for row in changes.medications {
                if let mine = medications[row.id],
                   keepsLocal(updatedAt: mine.updatedAt, serverUpdatedAt: mine.serverUpdatedAt, deletedAt: mine.deletedAt,
                              pulledUpdatedAt: row.updatedAt, pulledDeletedAt: row.deletedAt) {
                    // One column, as writing back the times GRDB read may shift them a millisecond.
                    try Medication.filter(key: row.id).updateAll(db, Column("serverUpdatedAt").set(to: row.updatedAt))
                } else {
                    try row.medication(profileId: profileId).upsert(db)
                }
            }
            let medicationIds = Set(medications.keys).union(changes.medications.map(\.id))

            let schedules = Dictionary(uniqueKeysWithValues: try Schedule.fetchAll(db).map { ($0.id, $0) })
            let pulledSchedules = changes.schedules.filter { medicationIds.contains($0.medicationId) }
            for row in pulledSchedules {
                if let mine = schedules[row.id],
                   keepsLocal(updatedAt: mine.updatedAt, serverUpdatedAt: mine.serverUpdatedAt, deletedAt: mine.deletedAt,
                              pulledUpdatedAt: row.updatedAt, pulledDeletedAt: row.deletedAt) {
                    try Schedule.filter(key: row.id).updateAll(db, Column("serverUpdatedAt").set(to: row.updatedAt))
                } else {
                    try row.schedule.upsert(db)
                }
            }
            let scheduleIds = Set(schedules.keys).union(pulledSchedules.map(\.id))

            let appointments = Dictionary(uniqueKeysWithValues: try Appointment.fetchAll(db).map { ($0.id, $0) })
            for row in changes.appointments {
                if let mine = appointments[row.id],
                   keepsLocal(updatedAt: mine.updatedAt, serverUpdatedAt: mine.serverUpdatedAt, deletedAt: mine.deletedAt,
                              pulledUpdatedAt: row.updatedAt, pulledDeletedAt: row.deletedAt) {
                    try Appointment.filter(key: row.id).updateAll(db, Column("serverUpdatedAt").set(to: row.updatedAt))
                } else {
                    try row.appointment(profileId: profileId).upsert(db)
                }
            }

            let events = try DoseEvent.fetchAll(db)
            let eventsById = Dictionary(uniqueKeysWithValues: events.map { ($0.id, $0) })
            var eventsByDose: [String: DoseEvent] = [:]
            for event in events {
                if let key = doseKey(event.scheduleId, event.scheduledFor) { eventsByDose[key] = event }
            }
            // The phone keeps one mark per dose, so corrections stay on the server.
            for row in changes.doseEvents where row.previousEventId == nil && medicationIds.contains(row.medicationId)
                && row.scheduleId.map(scheduleIds.contains) ?? true {
                if let same = eventsById[row.id] {
                    if !same.synced { try DoseEvent.filter(key: row.id).updateAll(db, Column("synced").set(to: true)) }
                } else if let rival = doseKey(row.scheduleId, row.scheduledFor).flatMap({ eventsByDose[$0] }) {
                    // Another phone's mark reached the server first; this phone's never will.
                    guard !rival.synced else { continue }
                    try rival.delete(db)
                    try row.doseEvent(profileId: profileId).insert(db)
                } else {
                    try row.doseEvent(profileId: profileId).insert(db)
                }
            }

            for schedule in tidyPlans(try Schedule.fetchAll(db), now: now) {
                try schedule.update(db)
            }
        }
    }
}

nonisolated private func doseKey(_ scheduleId: String?, _ scheduledFor: Date?) -> String? {
    guard let scheduleId, let scheduledFor else { return nil }
    return "\(scheduleId) \(scheduledFor.milliseconds)"
}

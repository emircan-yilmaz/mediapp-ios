import Foundation
import GRDB

// Raw values are the API's names, don't rename.
nonisolated enum ReminderKind: String, Codable, CaseIterable, Hashable {
    case alarm, notification
}

// Stored as JSON, in the same form as the backend.
nonisolated struct AppointmentReminder: Codable, Equatable, Hashable {
    var minutesBefore: Int
    var kind: ReminderKind
}

// Mirrors the backend's appointments. Deletes are soft.
nonisolated struct Appointment: Codable, Equatable, Identifiable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "appointments"

    var id: String
    var profileId: String
    // The id of the series' first appointment; nil outside a series.
    var seriesId: String? = nil
    var title: String
    var location: String? = nil
    var notes: String? = nil
    var startsAt: Date
    var reminders: [AppointmentReminder] = []
    var createdAt: Date
    var updatedAt: Date
    var deletedAt: Date? = nil
}

nonisolated extension Appointment {
    func dayIn(_ zone: TimeZone) -> LocalDate {
        LocalDate(startsAt, in: zone)
    }
}

// All of today's, so one that just started stays in view; without any, the next one.
nonisolated func nearest(_ appointments: [Appointment], today: LocalDate, zone: TimeZone) -> [Appointment] {
    let upcoming = appointments.filter { $0.dayIn(zone) >= today }
    let todays = upcoming.filter { $0.dayIn(zone) == today }
    return todays.isEmpty ? Array(upcoming.prefix(1)) : todays
}

nonisolated extension AppDatabase {
    func appointments() -> AsyncValueObservation<[Appointment]> {
        ValueObservation.tracking { db in
            try Appointment
                .filter(Column("deletedAt") == nil)
                .order(Column("startsAt"))
                .fetchAll(db)
        }
        .values(in: queue)
    }

    // One transaction, so a series is never saved halfway.
    func save(_ appointments: [Appointment]) throws {
        try queue.write { db in
            for appointment in appointments {
                try appointment.upsert(db)
            }
        }
    }

    func delete(_ appointment: Appointment) throws {
        let now = Date.now
        var marked = appointment
        marked.deletedAt = now
        marked.updatedAt = now
        try queue.write { try marked.update($0) }
    }

    func deleteSeries(from seriesId: String, startsAt: Date, now: Date = .now) throws {
        _ = try queue.write { db in
            try Appointment
                .filter(Column("seriesId") == seriesId && Column("startsAt") >= startsAt && Column("deletedAt") == nil)
                .updateAll(db, Column("deletedAt").set(to: now), Column("updatedAt").set(to: now))
        }
    }
}

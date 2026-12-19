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
    // Archived appointments leave the calendar but keep their history.
    var archivedAt: Date? = nil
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
    // All non-deleted appointments (including archived). Filtered in Swift like medications.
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

    func series(_ seriesId: String) throws -> [Appointment] {
        try queue.read { db in
            try Appointment
                .filter(Column("seriesId") == seriesId && Column("deletedAt") == nil)
                .order(Column("startsAt"))
                .fetchAll(db)
        }
    }

    func setArchived(_ appointment: Appointment, archived: Bool, later: Bool = false) throws -> Appointment {
        let now = Date.now
        let archivedAt = archived ? now : nil
        var saved = appointment
        saved.archivedAt = archivedAt
        saved.updatedAt = now
        try queue.write { db in
            if later, let seriesId = appointment.seriesId {
                try Appointment
                    .filter(Column("seriesId") == seriesId && Column("startsAt") >= appointment.startsAt && Column("deletedAt") == nil)
                    .updateAll(db, Column("archivedAt").set(to: archivedAt), Column("updatedAt").set(to: now))
            } else {
                try saved.update(db)
            }
        }
        return saved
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

    func replaceSeriesFrom(seriesId: String, from: Date, rows: [Appointment], now: Date = .now) throws {
        try queue.write { db in
            try Appointment
                .filter(Column("seriesId") == seriesId && Column("startsAt") >= from && Column("deletedAt") == nil)
                .updateAll(db, Column("deletedAt").set(to: now), Column("updatedAt").set(to: now))
            for row in rows {
                try row.upsert(db)
            }
        }
    }
}

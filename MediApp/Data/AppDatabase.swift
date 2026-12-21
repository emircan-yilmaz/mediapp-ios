import Foundation
import GRDB

nonisolated struct AppDatabase {
    let queue: DatabaseQueue

    init(_ queue: DatabaseQueue) throws {
        try Self.migrator.migrate(queue)
        self.queue = queue
    }

    static func onDisk() throws -> AppDatabase {
        let folder = URL.applicationSupportDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "mediapp.sqlite")
        return try AppDatabase(DatabaseQueue(path: file.path(percentEncoded: false)))
    }

    // One connection for the process; ValueObservation misses writes from other connections.
    static let shared = try! onDisk()

    // Never edit a shipped migration; add a new one.
    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "medications") { t in
                t.primaryKey("id", .text)
                t.column("profileId", .text).notNull()
                t.column("name", .text).notNull()
                t.column("strength", .text)
                t.column("form", .text).notNull()
                t.column("notes", .text)
                t.column("color", .text)
                t.column("expiryDate", .text)
                t.column("openedOn", .text)
                t.column("discardDaysAfterOpening", .integer)
                t.column("archivedAt", .datetime)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
            }
            try db.create(table: "schedules") { t in
                t.primaryKey("id", .text)
                t.column("medicationId", .text).notNull().indexed().references("medications")
                t.column("startDate", .text).notNull()
                t.column("endDate", .text)
                t.column("doseAmount", .double).notNull()
                t.column("doseUnit", .text).notNull()
                t.column("instructions", .text)
                t.column("rule", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
            }
        }
        migrator.registerMigration("v2") { db in
            try db.create(table: "dose_events") { t in
                t.primaryKey("id", .text)
                t.column("profileId", .text).notNull()
                t.column("medicationId", .text).notNull().indexed().references("medications")
                t.column("scheduleId", .text).references("schedules")
                t.column("scheduledFor", .datetime)
                t.column("action", .text).notNull()
                t.column("occurredAt", .datetime).notNull()
                t.column("previousEventId", .text)
                t.column("recordedByUserId", .text)
                t.column("source", .text).notNull()
                t.column("createdAt", .datetime).notNull()
            }
            // shortcut: one event per dose; drop this index when undo and corrections arrive.
            try db.create(indexOn: "dose_events", columns: ["scheduleId", "scheduledFor"], options: .unique)
        }
        migrator.registerMigration("v3") { db in
            try db.create(table: "appointments") { t in
                t.primaryKey("id", .text)
                t.column("profileId", .text).notNull()
                t.column("seriesId", .text)
                t.column("title", .text).notNull()
                t.column("location", .text)
                t.column("notes", .text)
                t.column("startsAt", .datetime).notNull()
                t.column("reminders", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("deletedAt", .datetime)
            }
        }
        migrator.registerMigration("v4") { db in
            try db.alter(table: "appointments") { t in
                t.add(column: "archivedAt", .datetime)
            }
        }
        migrator.registerMigration("v5") { db in
            for table in ["medications", "schedules", "appointments"] {
                try db.alter(table: table) { t in
                    t.add(column: "serverUpdatedAt", .datetime)
                }
            }
            try db.alter(table: "dose_events") { t in
                t.add(column: "synced", .boolean).notNull().defaults(to: false)
            }
        }
        return migrator
    }
}

// UUIDv7, time-ordered.
nonisolated func newId() -> String {
    // Variant bits come from the random UUID.
    var bytes = UUID().uuid
    let milliseconds = UInt64(Date.now.timeIntervalSince1970 * 1000)
    withUnsafeMutableBytes(of: &bytes) { raw in
        for i in 0..<6 {
            raw[i] = UInt8(truncatingIfNeeded: milliseconds >> (40 - 8 * i))
        }
        raw[6] = raw[6] & 0x0F | 0x70
    }
    return UUID(uuid: bytes).uuidString.lowercased()
}

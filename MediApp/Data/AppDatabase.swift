import Foundation
import GRDB

/// The phone's own database. Tables mirror the backend's: the same fields, ids made on the device.
nonisolated struct AppDatabase {
    let queue: DatabaseQueue

    /// Brings the tables up to date before anything reads them.
    init(_ queue: DatabaseQueue) throws {
        try Self.migrator.migrate(queue)
        self.queue = queue
    }

    /// The app's database file, in Application Support: the app's own files, which the user does not see.
    static func onDisk() throws -> AppDatabase {
        let folder = URL.applicationSupportDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "mediapp.sqlite")
        return try AppDatabase(DatabaseQueue(path: file.path(percentEncoded: false)))
    }

    /// The app's database, opened once for the whole process. The screens and the alarm's buttons write through this
    /// one connection, so every change reaches the screens. Nothing works without it, and failing to open it means a
    /// broken install, not something to work around.
    static let shared = try! onDisk()

    // Each migration runs once on a phone, in order. A migration that has shipped is never edited; a change is a
    // new migration, so the rows already on the phone are kept.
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
            // shortcut: one event per planned dose, so a button tapped twice is saved once; when undo and corrections
            // arrive, more than one event can name the same dose and this index must change. An index, unlike a table
            // constraint, can then be dropped without rebuilding the table.
            try db.create(indexOn: "dose_events", columns: ["scheduleId", "scheduledFor"], options: .unique)
        }
        return migrator
    }
}

/// A UUIDv7 as lowercase text, like the ids made on Android: it starts with the time in milliseconds, so records can
/// be created offline and ids made later sort later.
nonisolated func newId() -> String {
    // A random UUID already carries the standard variant bits; only the time and the version are written over it.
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

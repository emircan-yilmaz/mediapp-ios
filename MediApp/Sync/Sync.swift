import Foundation
import GRDB
import os

final class Sync {
    private let database: AppDatabase
    private let account: Account
    private let profileId: String
    // Each job waits for the one before, so a token is refreshed once and signing out can't cross a sync.
    private var last: Task<Void, Never>?
    private var queued = false

    init(database: AppDatabase, account: Account, profileId: String) {
        self.database = database
        self.account = account
        self.profileId = profileId
    }

    func request() {
        guard !queued else { return }
        queued = true
        Task {
            try? await inOrder {
                self.queued = false
                await self.once()
            }
        }
    }

    // A few seconds after a change, so a burst of edits goes in one push.
    func watch() async {
        var delayed: Task<Void, Never>?
        do {
            for try await count in database.unsentCount() where count > 0 {
                delayed?.cancel()
                delayed = Task {
                    try? await Task.sleep(for: .seconds(3))
                    if !Task.isCancelled { request() }
                }
            }
        } catch {
            Logger.sync.error("Unsent rows could not be watched: \(error)")
        }
    }

    // nil asks about any account.
    func holdsAnotherAccount(_ userId: String?) throws -> Bool {
        guard let owner = account.owner else { return false }
        return try owner != userId && database.hasRecords()
    }

    func forgetRecords() async throws {
        try await inOrder { try self.database.deleteAllRecords() }
    }

    // Sends what it can first; what can't be sent waits for the next sign-in to the same account.
    func signOut() async {
        try? await inOrder {
            await self.once()
            await self.account.signOut()
        }
    }

    private func inOrder(_ job: @escaping () async throws -> Void) async throws {
        let previous = last
        let task = Task {
            await previous?.value
            try await job()
        }
        last = Task { _ = try? await task.value }
        try await task.value
    }

    private func once() async {
        guard let serverProfileId = account.serverProfileId else { return }
        let path = "/v1/profiles/\(serverProfileId)/changes"
        do {
            for page in try database.unsentRows().pages {
                let body = try SyncJSON.encoder.encode(page)
                _ = try await account.authorized { try await apiRequest("POST", path, body: body, token: $0) }
            }

            var cursor = account.cursor
            var pages: [Changes] = []
            repeat {
                let data = try await account.authorized { try await apiRequest("GET", "\(path)?after=\(cursor)", token: $0) }
                let page = try SyncJSON.decoder.decode(Changes.self, from: data)
                pages.append(page)
                cursor = page.cursor
            } while pages.last!.hasMore
            // All pages before writing: a schedule can come a page before its medication.
            let pulled = Changes(
                medications: pages.flatMap(\.medications),
                schedules: pages.flatMap(\.schedules),
                doseEvents: pages.flatMap(\.doseEvents),
                appointments: pages.flatMap(\.appointments),
                cursor: cursor,
                hasMore: false
            )
            if !(pulled.medications.isEmpty && pulled.schedules.isEmpty && pulled.doseEvents.isEmpty && pulled.appointments.isEmpty) {
                try database.apply(pulled, profileId: profileId, now: .now)
            }
            account.cursor = cursor
        } catch {
            // Offline or a server error; the next change or coming back to the app tries again.
            Logger.sync.warning("Sync failed: \(error)")
        }
    }
}

nonisolated extension Logger {
    static let sync = Logger(subsystem: "app.mediapp", category: "Sync")
}

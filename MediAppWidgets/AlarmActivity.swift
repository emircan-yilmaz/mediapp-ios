import AlarmKit
import AppIntents

// Built into both the app and the widget extension.

nonisolated struct NoMetadata: AlarmMetadata {}

struct StopAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Alarmı durdur"
    static let isDiscoverable = false

    @Parameter(title: "Alarm")
    var alarmID: String

    init() {
        alarmID = ""
    }

    init(alarmID: UUID) {
        self.alarmID = alarmID.uuidString
    }

    func perform() throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) {
            try AlarmManager.shared.stop(id: id)
        }
        return .result()
    }
}

// Runs in the app's process. The extension has no database.
struct TakeDosesIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "İlacı aldım"
    static let isDiscoverable = false

    @Parameter(title: "Alarm")
    var alarmID: String

    init() {
        alarmID = ""
    }

    init(alarmID: UUID) {
        self.alarmID = alarmID.uuidString
    }

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        if let id = UUID(uuidString: alarmID) {
            try await takeAlarmDoses(id, database: .shared, source: .notification)
        }
        #endif
        return .result()
    }
}

import AlarmKit
import AppIntents

// Compiled into the app as well as the widget extension: the app sets alarms of this type and runs the intents,
// the extension draws them and puts the intents on the buttons.

/// AlarmKit asks for a type for the data a Live Activity would show; the alarms have none.
nonisolated struct NoMetadata: AlarmMetadata {}

/// The Live Activity's stop button. It runs in the app's process, which the system starts in the background if
/// the app isn't running.
struct StopAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Alarmı durdur"
    // Only the alarm's own button runs it, so it stays out of Shortcuts.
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

/// The alarm's "Aldım", on its full-screen alert and on its card: records the alarm's doses as taken and stops it,
/// without opening the app. Like the stop button it runs in the app's process; the extension only puts it on the
/// card, so the work is left out of the extension, which has no database.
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

import AlarmKit
import AppIntents

// Compiled into the app as well as the widget extension: the app sets alarms of this type and runs the intent,
// the extension draws them and puts the intent on the button.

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

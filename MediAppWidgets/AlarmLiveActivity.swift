import ActivityKit
import AlarmKit
import AppIntents
import SwiftUI
import WidgetKit

/// A ringing alarm as a Live Activity: on the lock screen once the one-time full-screen alert is gone, and in the
/// Dynamic Island while the phone is in use. Without it both are an empty shape, with no name and no way to stop.
@main
struct AlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<NoMetadata>.self) { context in
            VStack(alignment: .leading, spacing: 12) {
                AlarmTitle(context: context)
                AlarmButtons(context: context)
            }
            .padding(16)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 12) {
                        AlarmTitle(context: context)
                        AlarmButtons(context: context)
                    }
                }
            } compactLeading: {
                AlarmIcon()
            } compactTrailing: {
                if case .alert(let alert) = context.state.mode {
                    Text(String(format: "%02d:%02d", alert.time.hour, alert.time.minute))
                        .monospacedDigit()
                }
            } minimal: {
                AlarmIcon()
            }
            .keylineTint(Color(.accent))
        }
    }
}

private typealias AlarmContext = ActivityViewContext<AlarmAttributes<NoMetadata>>

// The colors come from the app's asset catalog, which the extension shares, so they follow light and dark as the
// app's do.
private struct AlarmIcon: View {
    var body: some View {
        Image(systemName: "alarm.fill").foregroundStyle(Color(.accent))
    }
}

/// The medications due, as the app wrote them in the alarm's title.
private struct AlarmTitle: View {
    let context: AlarmContext

    var body: some View {
        Label {
            Text(context.attributes.presentation.alert.title).font(.headline).lineLimit(2)
        } icon: {
            AlarmIcon()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The full-screen alert's two buttons: "Aldım" records the doses as taken and stops the alarm, "Durdur" only stops
/// it.
private struct AlarmButtons: View {
    let context: AlarmContext

    var body: some View {
        HStack(spacing: 12) {
            Button(intent: StopAlarmIntent(alarmID: context.state.alarmID)) {
                Label("Durdur", systemImage: "stop.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Button(intent: TakeDosesIntent(alarmID: context.state.alarmID)) {
                Label("Aldım", systemImage: "checkmark").foregroundStyle(Color(.onAccent)).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .font(.headline)
        .controlSize(.large)
        .tint(Color(.accent))
    }
}

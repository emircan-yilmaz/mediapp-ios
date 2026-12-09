import AlarmKit
import GRDB
import SwiftUI
import UIKit

/// A ringing alarm, shown by the app itself: while the app is in front the system shows nothing of it, and tapping
/// the alarm in the Dynamic Island opens the app.
struct RingingAlarmScreen: View {
    let alarm: Alarm
    let database: AppDatabase
    // nil until the first query runs, so the title does not show as a placeholder first.
    @State private var tables: DoseTables?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "alarm.fill")
                .font(.system(size: 56))
                .foregroundStyle(Color(.accent))
                .accessibilityHidden(true)
            if case .fixed(let at) = alarm.schedule {
                Text(LocalTime(at, in: .current).description).font(.figtree(.largeTitle, .semibold))
            }
            if let title {
                Text(title)
                    .font(.figtree(.title2, .semibold))
                    .multilineTextAlignment(.center)
            }
            Spacer()
            Button {
                Task {
                    do {
                        try await takeAlarmDoses(alarm.id, database: database, source: .app)
                    } catch {
                        failed = true
                    }
                }
            } label: {
                Text("Aldım")
                    .font(.figtree(.headline, .semibold))
                    .foregroundStyle(Color(.onAccent))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button {
                // It may have been stopped elsewhere a moment ago; then there is nothing left to stop.
                try? AlarmManager.shared.stop(id: alarm.id)
            } label: {
                Text("Durdur")
                    .font(.figtree(.headline, .semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color(.text))
        .background(Color(.background))
        .alert("Yapılamadı. Bir daha dene.", isPresented: $failed) {}
        .task {
            do {
                for try await value in database.doseTables() {
                    tables = value
                }
            } catch {
                assertionFailure("The ringing alarm's doses could not be read: \(error)")
            }
        }
    }

    /// The medications due, as the alarm shows them.
    private var title: String? {
        guard let tables else { return nil }
        guard case .fixed(let at) = alarm.schedule,
              let ringing = doseAlarm(
                  ringingAt: at, medications: tables.medications, schedules: tables.schedules, events: tables.events,
                  zone: .current
              )
        else { return "İlaç saati" }
        return ringing.title
    }
}

/// Shows the ringing alarm's page in a window of its own, above the app's. Presented from the app's screens instead,
/// it would first close a sheet open on them, and what was typed in a form there would be lost.
final class RingingAlarmWindow {
    private var window: UIWindow?
    private var alarmId: Alarm.ID?

    /// Shows `alarm`'s page, or takes the page away when nil.
    func show(_ alarm: Alarm?, database: AppDatabase, colorScheme: ColorScheme?) {
        guard alarm?.id != alarmId else { return }
        window?.isHidden = true
        window = nil
        alarmId = nil
        guard let alarm, let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert
        window.rootViewController = UIHostingController(
            rootView: RingingAlarmScreen(alarm: alarm, database: database).preferredColorScheme(colorScheme)
        )
        // VoiceOver reads only this window while it is up, as it would a page covering the app.
        window.accessibilityViewIsModal = true
        window.makeKeyAndVisible()
        self.window = window
        alarmId = alarm.id
    }
}

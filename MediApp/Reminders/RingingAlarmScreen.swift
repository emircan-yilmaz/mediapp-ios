import AlarmKit
import GRDB
import SwiftUI
import UIKit

struct RingingAlarmScreen: View {
    let alarm: Alarm
    let database: AppDatabase
    @State private var tables: DoseTables?
    @State private var appointments: [Appointment]?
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
            if let subtitle {
                Text(subtitle)
                    .font(.figtree(.subheadline))
                    .foregroundStyle(Color(.secondaryText))
                    .multilineTextAlignment(.center)
            }
            Spacer()
            if ringing?.hasDoses == true {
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
            } else {
                Button {
                    try? AlarmManager.shared.stop(id: alarm.id)
                } label: {
                    Text("Tamam")
                        .font(.figtree(.headline, .semibold))
                        .foregroundStyle(Color(.onAccent))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            Button {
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
        .task {
            do {
                for try await rows in database.appointments() {
                    appointments = rows
                }
            } catch {
                assertionFailure("The ringing alarm's appointments could not be read: \(error)")
            }
        }
    }

    private var ringing: AppointmentAlarm? {
        guard let tables, let appointments, case .fixed(let at) = alarm.schedule else { return nil }
        return appointmentAlarm(
            ringingAt: at, appointments: appointments, medications: tables.medications, schedules: tables.schedules,
            events: tables.events, zone: .current
        )
    }

    private var title: String? {
        guard tables != nil, appointments != nil else { return nil }
        return ringing?.title ?? "İlaç saati"
    }

    private var subtitle: String? {
        guard let ringing else { return nil }
        let doses = ringing.doses.map { [$0.medication.name, $0.medication.strength].compactMap(\.self).joined(separator: " ") }
        return [doses, ringing.appointments.map(\.title)]
            .map { $0.joined(separator: ", ") }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

// Own window. Presenting over the app would close an open sheet and lose what was typed.
final class RingingAlarmWindow {
    private var window: UIWindow?
    private var alarmId: Alarm.ID?

    // nil hides it.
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
        window.accessibilityViewIsModal = true
        window.makeKeyAndVisible()
        self.window = window
        alarmId = alarm.id
    }
}
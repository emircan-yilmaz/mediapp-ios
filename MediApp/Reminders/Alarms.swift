import AlarmKit
import CryptoKit
import Foundation
import GRDB
import SwiftUI

/// The planned doses due at the same moment: they ring as one alarm.
nonisolated struct DoseAlarm: Equatable {
    let at: Date
    let doses: [PlannedDose]

    /// "Beloc 50 mg · 1 tablet", or the medications side by side when several are due. It is all the alarm shows,
    /// and it shows on the lock screen too.
    var title: String {
        let names = doses.map { [$0.medication.name, $0.medication.strength].compactMap(\.self).joined(separator: " ") }
        guard names.count == 1, let schedule = doses.first?.dose.schedule else {
            return names.joined(separator: ", ")
        }
        return "\(names[0]) · \(formatAmount(schedule.doseAmount)) \(schedule.doseUnit)"
    }

    /// Made from everything the alarm shows and stands for, so an alarm already set keeps its id, and a change gets
    /// a new one that replaces it.
    var id: UUID {
        let content = [alarmVersion, at.timeIntervalSince1970.description, title] + doses.map(\.dose.schedule.id)
        let hash = Array(SHA256.hash(data: Data(content.joined(separator: "\n").utf8)))
        var uuid = UUID().uuid
        withUnsafeMutableBytes(of: &uuid) { $0.copyBytes(from: hash[..<16]) }
        return UUID(uuid: uuid)
    }
}

// Part of every alarm's id. Raised when the alarms' buttons or look change, so the alarms set before are replaced too.
nonisolated private let alarmVersion = "2"

// shortcut: AlarmKit's limit is not documented; others run about a hundred alarms, so 30 is kept well below it.
// Raise it if alarms run out for people who take many doses a day and rarely open the app.
nonisolated private let maxAlarms = 30

/// The alarms to set: one for each of the next moments after `now` with a planned dose not answered yet, at most
/// `maxAlarms`. Archived medications and those taken when needed have none.
nonisolated func doseAlarms(
    medications: [Medication],
    schedules: [Schedule],
    events: [DoseEvent],
    now: Date,
    zone: TimeZone
) -> [DoseAlarm] {
    let today = LocalDate(now, in: zone)
    // The longest gap a schedule allows is 365 days (every n days), so a year ahead holds the next dose of each.
    let upcoming = plannedDoses(
        from: today, to: today.adding(days: 366), medications: medications, schedules: schedules, events: events,
        now: now, zone: zone
    )
    .filter { $0.status == .upcoming }
    return Dictionary(grouping: upcoming, by: \.dose.at)
        .sorted { $0.key < $1.key }
        .prefix(maxAlarms)
        .map { DoseAlarm(at: $0.key, doses: $0.value) }
}

/// The alarm ringing for `at`, made the way `doseAlarms` made it before that moment: same doses, same title, same id,
/// unless the doses changed since. nil when none is left unanswered.
nonisolated func doseAlarm(
    ringingAt at: Date,
    medications: [Medication],
    schedules: [Schedule],
    events: [DoseEvent],
    zone: TimeZone
) -> DoseAlarm? {
    let day = LocalDate(at, in: zone)
    let doses = plannedDoses(
        from: day, to: day, medications: medications, schedules: schedules, events: events,
        now: at.addingTimeInterval(-1), zone: zone
    )
    .filter { $0.dose.at == at && $0.status == .upcoming }
    return doses.isEmpty ? nil : DoseAlarm(at: at, doses: doses)
}

/// Sets an alarm for each of the next moments with a dose and removes the alarms no longer needed. Runs when the app
/// starts or comes back, after every change to the tables and when the permission is given, so the screens that
/// change medications need not know about alarms. AlarmKit rings them while the app is closed. Returns the sync for
/// the alarm's buttons to wait for, as the app may be in the background only until they finish.
@discardableResult
func syncAlarms(_ database: AppDatabase) -> Task<Void, Never> {
    let previous = lastSync
    let sync = Task {
        await previous?.value
        do {
            try await setAlarms(database)
        } catch {
            assertionFailure("The alarms could not be set: \(error)")
        }
    }
    lastSync = sync
    return sync
}

// Each sync waits for the one before it, so two never set or cancel the same alarm at once.
private var lastSync: Task<Void, Never>?

private func setAlarms(_ database: AppDatabase) async throws {
    let manager = AlarmManager.shared
    // Without the permission, AlarmKit would ask for it on the first alarm, out of the blue; the card asks instead.
    guard manager.authorizationState == .authorized else { return }
    let tables = try await database.queue.read(DoseTables.fetch)
    let now = Date.now
    let wanted = doseAlarms(
        medications: tables.medications, schedules: tables.schedules, events: tables.events, now: now, zone: .current
    )
    let wantedIds = Set(wanted.map(\.id))
    let set = try manager.alarms
    for alarm in set where !wantedIds.contains(alarm.id) {
        // A ringing alarm is left alone, and so is one whose time has come: AlarmKit can be a little late with it.
        guard alarm.state == .scheduled, case .fixed(let at) = alarm.schedule, at > now else { continue }
        try manager.cancel(id: alarm.id)
    }
    let setIds = Set(set.map(\.id))
    for alarm in wanted where !setIds.contains(alarm.id) {
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: alarm.title),
            // iOS 26.1 and later draw their own stop button and ignore this one.
            stopButton: AlarmButton(text: "Durdur", textColor: .white, systemImageName: "stop.circle"),
            // The system fills it with the tint, which the alert, always dark, draws in its dark value.
            secondaryButton: AlarmButton(
                text: "Aldım", textColor: Color(.onAccent), systemImageName: "checkmark.circle"
            ),
            // The button runs TakeDosesIntent instead of AlarmKit's own snooze.
            secondaryButtonBehavior: .custom
        )
        let attributes = AlarmAttributes<NoMetadata>(
            presentation: AlarmPresentation(alert: alert), tintColor: Color(.accent)
        )
        _ = try await manager.schedule(
            id: alarm.id,
            configuration: .alarm(
                schedule: .fixed(alarm.at), attributes: attributes, secondaryIntent: TakeDosesIntent(alarmID: alarm.id)
            )
        )
    }
}

/// The alarm's "Aldım", on its full-screen alert, its card and the app's page alike: records the ringing alarm's doses
/// as taken, stops it and sets the alarms again, since a dose taken late moves an interval's next ones.
func takeAlarmDoses(_ id: Alarm.ID, database: AppDatabase, source: DoseEventSource) async throws {
    let manager = AlarmManager.shared
    if let alarm = try manager.alarms.first(where: { $0.id == id }), case .fixed(let at) = alarm.schedule {
        let tables = try await database.queue.read(DoseTables.fetch)
        let ringing = doseAlarm(
            ringingAt: at, medications: tables.medications, schedules: tables.schedules, events: tables.events,
            zone: .current
        )
        try database.answer(ringing?.doses ?? [], .taken, source: source)
    }
    // It may have been stopped elsewhere a moment ago; then there is nothing left to stop.
    try? manager.stop(id: id)
    await syncAlarms(database).value
}

/// Asks for the alarm permission. Shown on the medications screen while there is a dose to remind and no permission.
struct AlarmPermissionCard: View {
    @Binding var permission: AlarmManager.AuthorizationState
    let database: AppDatabase
    @Environment(\.openURL) private var openURL

    var body: some View {
        // iOS asks only once; after a refusal, only Settings can give the permission.
        let refused = permission == .denied
        VStack(alignment: .leading, spacing: 8) {
            Text("Hatırlatmalar kapalı").font(.figtree(.headline, .semibold))
            Text(
                refused
                    ? "İlaç saati gelince alarmın çalması için Ayarlar'da alarmlara izin ver."
                    : "İlaç saati gelince alarmın çalması için izin ver."
            )
            Button {
                if refused {
                    openURL(URL(string: UIApplication.openSettingsURLString)!)
                } else {
                    Task {
                        permission = (try? await AlarmManager.shared.requestAuthorization()) ?? permission
                        syncAlarms(database)
                    }
                }
            } label: {
                Text(refused ? "Ayarları aç" : "İzin ver")
                    .font(.figtree(.headline, .semibold))
                    .foregroundStyle(Color(.onAccent))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.accentContainer), in: .rect(cornerRadius: 20))
    }
}

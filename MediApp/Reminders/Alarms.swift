import AlarmKit
import CryptoKit
import Foundation
import GRDB
import SwiftUI

nonisolated struct DoseAlarm: Equatable {
    let at: Date
    let doses: [PlannedDose]

    var title: String {
        let names = doses.map { [$0.medication.name, $0.medication.strength].compactMap(\.self).joined(separator: " ") }
        guard names.count == 1, let schedule = doses.first?.dose.schedule else {
            return names.joined(separator: ", ")
        }
        return "\(names[0]) · \(formatAmount(schedule.doseAmount)) \(schedule.doseUnit)"
    }

    // Content hash, so an unchanged alarm keeps its id and a changed one gets replaced.
    var id: UUID {
        let content = [alarmVersion, at.timeIntervalSince1970.description, title] + doses.map(\.dose.schedule.id)
        let hash = Array(SHA256.hash(data: Data(content.joined(separator: "\n").utf8)))
        var uuid = UUID().uuid
        withUnsafeMutableBytes(of: &uuid) { $0.copyBytes(from: hash[..<16]) }
        return UUID(uuid: uuid)
    }
}

// Bump when the alarm's look or buttons change, to replace alarms already set.
nonisolated private let alarmVersion = "2"

// shortcut: AlarmKit's limit is undocumented (others run ~100); raise if heavy users run out of alarms.
nonisolated private let maxAlarms = 30

nonisolated func doseAlarms(
    medications: [Medication],
    schedules: [Schedule],
    events: [DoseEvent],
    now: Date,
    zone: TimeZone
) -> [DoseAlarm] {
    let today = LocalDate(now, in: zone)
    // everyNDays allows up to 365 days, so a year ahead holds each schedule's next dose.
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

// Rebuilds the alarm as it was set. nil when nothing is left unanswered.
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

// Alarm buttons await this, since the app may be suspended right after.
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

// Each sync waits for the previous one, so two never touch the same alarm at once.
private var lastSync: Task<Void, Never>?

private func setAlarms(_ database: AppDatabase) async throws {
    let manager = AlarmManager.shared
    // Otherwise AlarmKit would ask for permission on the first alarm; the card asks instead.
    guard manager.authorizationState == .authorized else { return }
    let tables = try await database.queue.read(DoseTables.fetch)
    let now = Date.now
    let wanted = doseAlarms(
        medications: tables.medications, schedules: tables.schedules, events: tables.events, now: now, zone: .current
    )
    let wantedIds = Set(wanted.map(\.id))
    let set = try manager.alarms
    for alarm in set where !wantedIds.contains(alarm.id) {
        // Leave ringing and due alarms alone; AlarmKit can fire a bit late.
        guard alarm.state == .scheduled, case .fixed(let at) = alarm.schedule, at > now else { continue }
        try manager.cancel(id: alarm.id)
    }
    let setIds = Set(set.map(\.id))
    for alarm in wanted where !setIds.contains(alarm.id) {
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: alarm.title),
            // iOS 26.1+ draws its own stop button and ignores this one.
            stopButton: AlarmButton(text: "Durdur", textColor: .white, systemImageName: "stop.circle"),
            // Filled with the tint's dark value; iOS always draws the alarm alert dark.
            secondaryButton: AlarmButton(
                text: "Aldım", textColor: Color(.onAccent), systemImageName: "checkmark.circle"
            ),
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
    // May already be stopped elsewhere.
    try? manager.stop(id: id)
    await syncAlarms(database).value
}

struct AlarmPermissionCard: View {
    @Binding var permission: AlarmManager.AuthorizationState
    let database: AppDatabase
    @Environment(\.openURL) private var openURL

    var body: some View {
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

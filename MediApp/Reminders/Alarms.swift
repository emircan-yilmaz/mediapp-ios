import AlarmKit
import CryptoKit
import Foundation
import GRDB
import SwiftUI

nonisolated private let alarmVersion = "2"
nonisolated let maxAlarms = 30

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

    var id: UUID {
        let content = [alarmVersion, at.timeIntervalSince1970.description, title] + doses.map(\.dose.schedule.id)
        let hash = Array(SHA256.hash(data: Data(content.joined(separator: "\n").utf8)))
        var uuid = UUID().uuid
        withUnsafeMutableBytes(of: &uuid) { $0.copyBytes(from: hash[..<16]) }
        return UUID(uuid: uuid)
    }
}

nonisolated struct AppointmentAlarm: Equatable {
    let at: Date
    var appointments: [Appointment]
    var doses: [PlannedDose]

    var title: String {
        if !doses.isEmpty && !appointments.isEmpty {
            // Both doses and appointments at the same time: show both (like Android: "İlaç saati geldi · Randevun var")
            let doseNames = doses.map { [$0.medication.name, $0.medication.strength].compactMap(\.self).joined(separator: " ") }
            let doseTitle: String
            if doseNames.count == 1, let schedule = doses.first?.dose.schedule {
                doseTitle = "\(doseNames[0]) · \(formatAmount(schedule.doseAmount)) \(schedule.doseUnit)"
            } else {
                doseTitle = doseNames.joined(separator: ", ")
            }
            let apptTitle = appointments.map(\.title).joined(separator: ", ")
            return "\(doseTitle) · Randevun var: \(apptTitle)"
        } else if !doses.isEmpty {
            let names = doses.map { [$0.medication.name, $0.medication.strength].compactMap(\.self).joined(separator: " ") }
            guard names.count == 1, let schedule = doses.first?.dose.schedule else {
                return names.joined(separator: ", ")
            }
            return "\(names[0]) · \(formatAmount(schedule.doseAmount)) \(schedule.doseUnit)"
        } else {
            let names = appointments.map(\.title)
            return "Randevun var: \(names.joined(separator: ", "))"
        }
    }

    var hasDoses: Bool {
        !doses.isEmpty
    }

    var id: UUID {
        let content = [alarmVersion, at.timeIntervalSince1970.description, title] +
            doses.map(\.dose.schedule.id) + appointments.map(\.id)
        let hash = Array(SHA256.hash(data: Data(content.joined(separator: "\n").utf8)))
        var uuid = UUID().uuid
        withUnsafeMutableBytes(of: &uuid) { $0.copyBytes(from: hash[..<16]) }
        return UUID(uuid: uuid)
    }
}

nonisolated func doseAlarms(
    medications: [Medication],
    schedules: [Schedule],
    events: [DoseEvent],
    now: Date,
    zone: TimeZone
) -> [DoseAlarm] {
    let today = LocalDate(now, in: zone)
    let active = medications.filter { $0.archivedAt == nil }
    let upcoming = plannedDoses(
        from: today, to: today.adding(days: 366), medications: active, schedules: schedules, events: events,
        now: now, zone: zone
    )
    .filter { $0.status == .upcoming }
    return Dictionary(grouping: upcoming, by: \.dose.at)
        .sorted { $0.key < $1.key }
        .prefix(maxAlarms)
        .map { DoseAlarm(at: $0.key, doses: $0.value) }
}

nonisolated func appointmentAlarms(
    appointments: [Appointment],
    medications: [Medication],
    schedules: [Schedule],
    events: [DoseEvent],
    now: Date,
    zone: TimeZone
) -> [AppointmentAlarm] {
    let today = LocalDate(now, in: zone)
    let upcomingAppointments = appointments.filter {
        $0.archivedAt == nil && $0.dayIn(zone) >= today && $0.reminders.contains { $0.kind == .alarm }
    }
    let doseAlarmsList = doseAlarms(
        medications: medications, schedules: schedules, events: events, now: now, zone: zone
    )

    var byTime: [Date: AppointmentAlarm] = [:]

    for appt in upcomingAppointments {
        for reminder in appt.reminders where reminder.kind == .alarm {
            let fireAt = appt.startsAt.addingTimeInterval(-Double(reminder.minutesBefore) * 60)
            guard fireAt > now else { continue }
            if var existing = byTime[fireAt] {
                existing.appointments.append(appt)
                byTime[fireAt] = existing
            } else {
                byTime[fireAt] = AppointmentAlarm(at: fireAt, appointments: [appt], doses: [])
            }
        }
    }

    for doseAlarm in doseAlarmsList {
        if var existing = byTime[doseAlarm.at] {
            existing.doses = doseAlarm.doses
            byTime[doseAlarm.at] = existing
        } else {
            byTime[doseAlarm.at] = AppointmentAlarm(at: doseAlarm.at, appointments: [], doses: doseAlarm.doses)
        }
    }

    return byTime.values
        .sorted { $0.at < $1.at }
        .prefix(maxAlarms)
        .map { $0 }
}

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

nonisolated func appointmentAlarm(
    ringingAt at: Date,
    appointments: [Appointment],
    medications: [Medication],
    schedules: [Schedule],
    events: [DoseEvent],
    zone: TimeZone
) -> AppointmentAlarm? {
    let day = LocalDate(at, in: zone)
    let doseAlarmsList = doseAlarms(
        medications: medications, schedules: schedules, events: events, now: at.addingTimeInterval(-1), zone: zone
    )
    let doseAlarm = doseAlarmsList.first { $0.at == at }

    let appts = appointments.filter { appt in
        appt.archivedAt == nil && appt.reminders.contains { reminder in
            reminder.kind == .alarm && appt.startsAt.addingTimeInterval(-Double(reminder.minutesBefore) * 60) == at
        }
    }

    if appts.isEmpty && doseAlarm == nil { return nil }
    return AppointmentAlarm(at: at, appointments: appts, doses: doseAlarm?.doses ?? [])
}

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

private var lastSync: Task<Void, Never>?

private func setAlarms(_ database: AppDatabase) async throws {
    let manager = AlarmManager.shared
    guard manager.authorizationState == .authorized else { return }
    let tables = try await database.queue.read(DoseTables.fetch)
    let appointments = try await database.queue.read { db in
        try Appointment
            .filter(Column("deletedAt") == nil)
            .order(Column("startsAt"))
            .fetchAll(db)
    }
    let now = Date.now
    let wanted = appointmentAlarms(
        appointments: appointments,
        medications: tables.medications,
        schedules: tables.schedules,
        events: tables.events,
        now: now,
        zone: .current
    )
    let wantedIds = Set(wanted.map(\.id))
    let set = try manager.alarms
    for alarm in set where !wantedIds.contains(alarm.id) {
        guard alarm.state == .scheduled, case .fixed(let at) = alarm.schedule, at > now else { continue }
        try manager.cancel(id: alarm.id)
    }
    let setIds = Set(set.map(\.id))
    for alarm in wanted where !setIds.contains(alarm.id) {
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: alarm.title),
            stopButton: AlarmButton(text: "Durdur", textColor: .white, systemImageName: "stop.circle"),
            secondaryButton: alarm.hasDoses ? AlarmButton(
                text: "Aldım", textColor: Color(.onAccent), systemImageName: "checkmark.circle"
            ) : nil,
            secondaryButtonBehavior: alarm.hasDoses ? .custom : nil
        )
        let attributes = AlarmAttributes<NoMetadata>(
            presentation: AlarmPresentation(alert: alert), tintColor: Color(.accent)
        )
        _ = try await manager.schedule(
            id: alarm.id,
            configuration: .alarm(
                schedule: .fixed(alarm.at),
                attributes: attributes,
                secondaryIntent: alarm.hasDoses ? TakeDosesIntent(alarmID: alarm.id) : nil
            )
        )
    }
}

func takeAlarmDoses(_ id: Alarm.ID, database: AppDatabase, source: DoseEventSource) async throws {
    let manager = AlarmManager.shared
    if let alarm = try manager.alarms.first(where: { $0.id == id }), case .fixed(let at) = alarm.schedule {
        let tables = try await database.queue.read(DoseTables.fetch)
        let appointments = try await database.queue.read { db in
            try Appointment
                .filter(Column("deletedAt") == nil)
                .order(Column("startsAt"))
                .fetchAll(db)
        }
        let ringing = appointmentAlarm(
            ringingAt: at,
            appointments: appointments,
            medications: tables.medications,
            schedules: tables.schedules,
            events: tables.events,
            zone: .current
        )
        try database.answer(ringing?.doses ?? [], .taken, source: source)
    }
    try? manager.stop(id: id)
    await syncAlarms(database).value
}

struct AlarmPermissionCard: View {
    @Binding var permission: AlarmManager.AuthorizationState
    @Binding var notificationPermission: UNAuthorizationStatus
    let database: AppDatabase
    var kinds: Set<ReminderKind> = [.alarm]
    @Environment(\.openURL) private var openURL

    var needsAlarmPermission: Bool {
        kinds.contains(.alarm)
    }

    var needsNotificationPermission: Bool {
        kinds.contains(.notification)
    }

    var body: some View {
        let alarmRefused = permission == .denied
        let notificationRefused = notificationPermission == .denied
        let showAlarm = needsAlarmPermission && permission != .authorized
        let showNotification = needsNotificationPermission && notificationPermission != .authorized

        VStack(alignment: .leading, spacing: 8) {
            Text("Hatırlatmalar kapalı").font(.figtree(.headline, .semibold))
            if showAlarm {
                Text(
                    alarmRefused
                        ? "İlaç saati gelince alarmın çalması için Ayarlar'da alarmlara izin ver."
                        : "İlaç saati gelince alarmın çalması için izin ver."
                )
            }
            if showNotification {
                Text(
                    notificationRefused
                        ? "Randevu hatırlatmaları için Ayarlar'da bildirimlere izin ver."
                        : "Randevu hatırlatmaları için bildirim izni ver."
                )
            }
            if showAlarm {
                Button {
                    if alarmRefused {
                        openURL(URL(string: UIApplication.openSettingsURLString)!)
                    } else {
                        Task {
                            permission = (try? await AlarmManager.shared.requestAuthorization()) ?? permission
                            syncAlarms(database)
                        }
                    }
                } label: {
                    Text(alarmRefused ? "Ayarları aç" : "İzin ver (Alarm)")
                        .font(.figtree(.headline, .semibold))
                        .foregroundStyle(Color(.onAccent))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            if showNotification {
                Button {
                    if notificationRefused {
                        openURL(URL(string: UIApplication.openSettingsURLString)!)
                    } else {
                        Task {
                            notificationPermission = await requestNotificationPermission()
                            try? await scheduleAppointmentNotifications(database)
                        }
                    }
                } label: {
                    Text(notificationRefused ? "Ayarları aç" : "İzin ver (Bildirim)")
                        .font(.figtree(.headline, .semibold))
                        .foregroundStyle(Color(.onAccent))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.accentContainer), in: .rect(cornerRadius: 20))
    }
}
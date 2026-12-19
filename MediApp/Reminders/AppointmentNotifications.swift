import Foundation
import GRDB
import UserNotifications

nonisolated func appointmentNotificationIdentifiers(
    appointments: [Appointment],
    now: Date,
    zone: TimeZone
) -> [String] {
    var ids: [String] = []
    let today = LocalDate(now, in: zone)
    for appt in appointments where appt.archivedAt == nil && appt.dayIn(zone) >= today {
        for reminder in appt.reminders where reminder.kind == .notification {
            let fireAt = appt.startsAt.addingTimeInterval(-Double(reminder.minutesBefore) * 60)
            guard fireAt > now else { continue }
            ids.append("\(appt.id)-\(reminder.minutesBefore)-notification")
        }
    }
    return ids
}

nonisolated func appointmentNotificationContent(
    for appointment: Appointment,
    minutesBefore: Int,
    zone: TimeZone
) -> UNNotificationContent {
    let content = UNMutableNotificationContent()
    content.title = appointment.title
    var bodyParts: [String] = []
    let fireAt = appointment.startsAt.addingTimeInterval(-Double(minutesBefore) * 60)
    bodyParts.append(appointmentTime(fireAt, today: LocalDate(Date.now, in: zone), zone: zone))
    if let location = appointment.location {
        bodyParts.append(location)
    }
    if let notes = appointment.notes {
        bodyParts.append(notes)
    }
    content.body = bodyParts.joined(separator: "\n")
    content.sound = .default
    content.categoryIdentifier = "appointment_reminder"
    return content
}

func scheduleAppointmentNotifications(
    _ database: AppDatabase,
    notificationCenter: UNUserNotificationCenter = .current()
) async throws {
    let settings = await notificationCenter.notificationSettings()
    guard settings.authorizationStatus == .authorized else { return }

    let appointments = try await database.queue.read { db in
        try Appointment
            .filter(Column("deletedAt") == nil)
            .order(Column("startsAt"))
            .fetchAll(db)
    }
    let active = appointments.filter { $0.archivedAt == nil }
    let now = Date.now
    let zone = TimeZone.current

    // Compute all alarm fire times for appointments (to suppress notification at same minute).
    let alarmFireTimes: Set<Date> = Set(active.flatMap { appt in
        appt.reminders
            .filter { $0.kind == .alarm }
            .map { appt.startsAt.addingTimeInterval(-Double($0.minutesBefore) * 60) }
            .filter { $0 > now }
    })

    let existingIds = try await notificationCenter.pendingNotificationRequests()
        .filter { $0.identifier.hasSuffix("-notification") }
        .map(\.identifier)

    let wantedIds = appointmentNotificationIdentifiers(appointments: active, now: now, zone: zone)

    for id in existingIds where !wantedIds.contains(id) {
        notificationCenter.removePendingNotificationRequests(withIdentifiers: [id])
    }

    for appt in active {
        for reminder in appt.reminders where reminder.kind == .notification {
            let fireAt = appt.startsAt.addingTimeInterval(-Double(reminder.minutesBefore) * 60)
            guard fireAt > now else { continue }
            // Same-minute rule: if an alarm exists at this exact fire time, skip notification.
            if alarmFireTimes.contains(fireAt) { continue }
            let id = "\(appt.id)-\(reminder.minutesBefore)-notification"
            guard !existingIds.contains(id) else { continue }

            let content = appointmentNotificationContent(for: appt, minutesBefore: reminder.minutesBefore, zone: zone)
            let components = Calendar.current.dateComponents(in: zone, from: fireAt)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
            try? await notificationCenter.add(request)
        }
    }
}

func cancelAppointmentNotifications(
    for appointmentId: String,
    notificationCenter: UNUserNotificationCenter = .current()
) {
    let ids = [
        "\(appointmentId)-15-notification",
        "\(appointmentId)-30-notification",
        "\(appointmentId)-60-notification",
        "\(appointmentId)-120-notification",
        "\(appointmentId)-180-notification",
        "\(appointmentId)-360-notification",
        "\(appointmentId)-720-notification",
        "\(appointmentId)-1440-notification",
    ]
    notificationCenter.removePendingNotificationRequests(withIdentifiers: ids)
}

func requestNotificationPermission() async -> UNAuthorizationStatus {
    let center = UNUserNotificationCenter.current()
    let settings = await center.notificationSettings()
    if settings.authorizationStatus == .authorized { return .authorized }
    if settings.authorizationStatus == .denied { return .denied }
    do {
        let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        return granted ? .authorized : .denied
    } catch {
        return .denied
    }
}

func notificationPermissionStatus() async -> UNAuthorizationStatus {
    await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
}
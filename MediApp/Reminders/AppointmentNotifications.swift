import Foundation
import GRDB
import UserNotifications

nonisolated struct AppointmentNotification {
    let id: String
    let appointment: Appointment
    let at: Date
}

// An alarm at the same minute already tells it, so that notification is left out. iOS keeps 64 pending at most, so the
// soonest are set and the rest once the app opens after those have gone.
nonisolated func appointmentNotifications(appointments: [Appointment], now: Date) -> [AppointmentNotification] {
    let active = appointments.filter { $0.archivedAt == nil }
    let alarmTimes = Set(active.flatMap { appt in
        appt.reminders.filter { $0.kind == .alarm }.map { appt.startsAt.addingTimeInterval(-Double($0.minutesBefore) * 60) }
    })
    return active.flatMap { appt in
        appt.reminders.filter { $0.kind == .notification }.compactMap { reminder in
            let at = appt.startsAt.addingTimeInterval(-Double(reminder.minutesBefore) * 60)
            guard at > now, !alarmTimes.contains(at) else { return nil }
            return AppointmentNotification(id: "\(appt.id)-\(reminder.minutesBefore)-notification", appointment: appt, at: at)
        }
    }
    .sorted { $0.at < $1.at }
    .prefix(64)
    .map(\.self)
}

// "11 Aralık Cuma · 14:30" rather than "Yarın", which would be wrong when the notification is read a day later.
nonisolated func appointmentNotificationContent(for appointment: Appointment, zone: TimeZone) -> UNNotificationContent {
    let day = LocalDate(appointment.startsAt, in: zone)
    let time = "\(day.dayMonthDisplay) \(weekdayName(day.isoWeekday)) · \(LocalTime(appointment.startsAt, in: zone))"
    let content = UNMutableNotificationContent()
    content.title = appointment.title
    content.body = [time, appointment.location, appointment.notes].compactMap(\.self).joined(separator: "\n")
    content.sound = .default
    return content
}

func scheduleAppointmentNotifications(
    _ database: AppDatabase,
    notificationCenter: UNUserNotificationCenter = .current()
) async throws {
    let settings = await notificationCenter.notificationSettings()
    guard settings.authorizationStatus == .authorized else { return }

    let appointments = try await database.queue.read { db in
        try Appointment.filter(Column("deletedAt") == nil).fetchAll(db)
    }
    let planned = appointmentNotifications(appointments: appointments, now: .now)
    let plannedIds = Set(planned.map(\.id))
    let stale = await notificationCenter.pendingNotificationRequests()
        .map(\.identifier)
        .filter { $0.hasSuffix("-notification") && !plannedIds.contains($0) }
    notificationCenter.removePendingNotificationRequests(withIdentifiers: stale)

    let zone = TimeZone.current
    for notification in planned {
        let components = Calendar.current.dateComponents(in: zone, from: notification.at)
        // Adding with a pending request's id replaces it, so an edited appointment's time and text are updated.
        let request = UNNotificationRequest(
            identifier: notification.id,
            content: appointmentNotificationContent(for: notification.appointment, zone: zone),
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        )
        try? await notificationCenter.add(request)
    }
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

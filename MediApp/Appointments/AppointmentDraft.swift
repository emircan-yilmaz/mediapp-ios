import Foundation

// Numbers stay as typed text until saving.
nonisolated struct AppointmentDraft: Equatable {
    var title = ""
    var location = ""
    var notes = ""
    var date: LocalDate? = nil
    var time: LocalTime? = nil
    var repeats = false
    var everyDays = "7"
    var count = "4"
    // Minutes before the appointment.
    // shortcut: one of each kind, so saving would drop any others; list them once something else can add more.
    var reminders: [ReminderKind: Int] = [:]
}

nonisolated enum AppointmentError: Hashable {
    case title, date, time, everyDays, count
}

// Same limits as the backend.
nonisolated extension AppointmentDraft {
    func errors() -> Set<AppointmentError> {
        var errors = Set<AppointmentError>()
        if title.trimmed.isEmpty { errors.insert(.title) }
        if date == nil { errors.insert(.date) }
        if time == nil { errors.insert(.time) }
        if repeats && Int(everyDays).flatMap({ (1...365).contains($0) ? $0 : nil }) == nil {
            errors.insert(.everyDays)
        }
        if repeats && Int(count).flatMap({ (2...100).contains($0) ? $0 : nil }) == nil {
            errors.insert(.count)
        }
        return errors
    }

    // nil until the fields it needs are filled in.
    func lastDate() -> LocalDate? {
        guard let date, !errors().contains(.everyDays), !errors().contains(.count) else { return nil }
        return date.adding(days: (Int(count)! - 1) * Int(everyDays)!)
    }

    // nil until both are picked.
    func start(zone: TimeZone) -> Date? {
        guard let date, let time else { return nil }
        return date.at(time, in: zone)
    }

    // The appointment is still ahead, but its reminder's time has gone by.
    func reminderPassed(kind: ReminderKind, zone: TimeZone, now: Date) -> Bool {
        guard let start = start(zone: zone), let minutes = reminders[kind] else { return false }
        return start > now && start.addingTimeInterval(-Double(minutes) * 60) <= now
    }

    // Only call when errors is empty. A series is saved as separate appointments, like on the backend.
    func toRows(profileId: String, saved: Appointment?, zone: TimeZone, now: Date) -> [Appointment] {
        let day = date!
        let clock = time!
        let reminders = ReminderKind.allCases.compactMap { kind in
            self.reminders[kind].map { AppointmentReminder(minutesBefore: $0, kind: kind) }
        }
        let first = Appointment(
            id: saved?.id ?? newId(),
            profileId: saved?.profileId ?? profileId,
            seriesId: saved?.seriesId,
            title: title.trimmed,
            location: location.trimmed.isEmpty ? nil : location.trimmed,
            notes: notes.trimmed.isEmpty ? nil : notes.trimmed,
            startsAt: day.at(clock, in: zone),
            reminders: reminders,
            createdAt: saved?.createdAt ?? now,
            updatedAt: now
        )
        guard repeats else { return [first] }
        let days = Int(everyDays)!
        return (0..<Int(count)!).map { i in
            var row = first
            row.id = i == 0 ? first.id : newId()
            row.seriesId = first.id
            // Days are added to the local time, so 10:00 stays 10:00 across daylight saving.
            row.startsAt = day.adding(days: i * days).at(clock, in: zone)
            return row
        }
    }
}

nonisolated func draftOf(_ appointment: Appointment, zone: TimeZone) -> AppointmentDraft {
    AppointmentDraft(
        title: appointment.title,
        location: appointment.location ?? "",
        notes: appointment.notes ?? "",
        date: LocalDate(appointment.startsAt, in: zone),
        time: LocalTime(appointment.startsAt, in: zone),
        reminders: Dictionary(appointment.reminders.map { ($0.kind, $0.minutesBefore) }) { _, last in last }
    )
}

nonisolated private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

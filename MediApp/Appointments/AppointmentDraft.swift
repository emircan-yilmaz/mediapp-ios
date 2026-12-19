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

// Same limits as the backend; an existing series can keep just this appointment.
nonisolated extension AppointmentDraft {
    func errors(seriesEdit: Bool = false) -> Set<AppointmentError> {
        var errors = Set<AppointmentError>()
        if title.trimmed.isEmpty { errors.insert(.title) }
        if date == nil { errors.insert(.date) }
        if time == nil { errors.insert(.time) }
        if repeats && Int(everyDays).flatMap({ (1...365).contains($0) ? $0 : nil }) == nil {
            errors.insert(.everyDays)
        }
        if repeats && Int(count).flatMap({ ((seriesEdit ? 1 : 2)...100).contains($0) ? $0 : nil }) == nil {
            errors.insert(.count)
        }
        return errors
    }

    // nil until the fields it needs are filled in.
    func lastDate(seriesEdit: Bool = false) -> LocalDate? {
        let found = errors(seriesEdit: seriesEdit)
        guard let date, !found.contains(.everyDays), !found.contains(.count) else { return nil }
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
        let first = toRow(profileId: profileId, saved: saved, zone: zone, now: now)
        guard repeats else { return [first] }
        let day = date!
        let clock = time!
        let days = Int(everyDays)!
        let seriesId = saved?.seriesId ?? first.id
        return (0..<Int(count)!).map { i in
            var row = first
            row.id = i == 0 ? first.id : newId()
            row.seriesId = seriesId
            // Days are added to the local time, so 10:00 stays 10:00 across daylight saving.
            row.startsAt = day.adding(days: i * days).at(clock, in: zone)
            return row
        }
    }

    func toRow(profileId: String, saved: Appointment?, zone: TimeZone, now: Date) -> Appointment {
        let day = date!
        let clock = time!
        let reminders = ReminderKind.allCases.compactMap { kind in
            self.reminders[kind].map { AppointmentReminder(minutesBefore: $0, kind: kind) }
        }
        return Appointment(
            id: saved?.id ?? newId(),
            profileId: saved?.profileId ?? profileId,
            seriesId: saved?.seriesId,
            title: title.trimmed,
            location: location.trimmed.isEmpty ? nil : location.trimmed,
            notes: notes.trimmed.isEmpty ? nil : notes.trimmed,
            startsAt: day.at(clock, in: zone),
            reminders: reminders,
            archivedAt: saved?.archivedAt,
            createdAt: saved?.createdAt ?? now,
            updatedAt: now
        )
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

// A series row opens with repeat fields inferred from the remaining rows in the same series.
nonisolated func draftOf(_ appointment: Appointment, series: [Appointment], zone: TimeZone) -> AppointmentDraft {
    var draft = draftOf(appointment, zone: zone)
    guard appointment.seriesId != nil else { return draft }
    let fromHere = series.filter { $0.startsAt >= appointment.startsAt }.sorted { $0.startsAt < $1.startsAt }
    let interval = zip(fromHere, fromHere.dropFirst())
        .map { $0.dayIn(zone).days(to: $1.dayIn(zone)) }
        .first { (1...365).contains($0) } ?? 7
    draft.repeats = true
    draft.everyDays = String(interval)
    draft.count = String(max(fromHere.count, 1))
    return draft
}

nonisolated private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

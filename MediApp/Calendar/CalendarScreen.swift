import AlarmKit
import GRDB
import SwiftUI
import UserNotifications

struct CalendarScreen: View {
    let database: AppDatabase
    let profileId: String
    @Binding var alarmPermission: AlarmManager.AuthorizationState
    @Binding var notificationPermission: UNAuthorizationStatus
    @State private var tables: DoseTables?
    @State private var appointments: [Appointment]?
    @State private var month = LocalDate(year: LocalDate.today.year, month: LocalDate.today.month, day: 1)
    @State private var selected = LocalDate.today
    @State private var saved: ExtraDose?
    @State private var failed = false
    @State private var openForm: AppointmentFormTarget?

    var body: some View {
        // Statuses also change with the clock. 30 s is close enough.
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            if let tables, let appointments {
                // Real now, not the tick's date, so a just-saved dose counts for the early warning.
                let now = Date.now
                let zone = TimeZone.current
                let gridStart = month.adding(days: 1 - month.isoWeekday)
                let gridEnd = gridStart.adding(days: 41)
                let doses = plannedDoses(
                    from: gridStart, to: gridEnd, medications: tables.medications, schedules: tables.schedules,
                    events: tables.events, now: now, zone: zone
                )
                let extras = extraDoses(
                    from: gridStart, to: gridEnd, medications: tables.medications, events: tables.events, zone: zone
                )
                let today = LocalDate(now, in: zone)
                content(
                    gridStart: gridStart,
                    dosesByDay: Dictionary(grouping: doses) { LocalDate($0.dose.at, in: zone) },
                    extrasByDay: Dictionary(grouping: extras) { LocalDate($0.event.occurredAt, in: zone) },
                    appointmentsByDay: Dictionary(grouping: appointments.filter { $0.archivedAt == nil }) { $0.dayIn(zone) },
                    asNeeded: asNeededMedications(
                        today: today, medications: tables.medications, schedules: tables.schedules,
                        events: tables.events, now: now
                    ),
                    today: today,
                    zone: zone
                )
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .trailing, spacing: 8) {
                if let appointments {
                    let reminderKinds = appointments
                        .filter { $0.archivedAt == nil && $0.startsAt > Date.now }
                        .flatMap { $0.reminders }.map { $0.kind }
                    let needsAlarm = reminderKinds.contains(.alarm)
                    let needsNotification = reminderKinds.contains(.notification)
                    if (needsAlarm || needsNotification) && (needsAlarm ? alarmPermission != .authorized : true || needsNotification ? notificationPermission != .authorized : true) {
                        AlarmPermissionCard(
                            permission: $alarmPermission,
                            notificationPermission: $notificationPermission,
                            database: database,
                            kinds: Set(reminderKinds)
                        )
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                if let saved {
                    Text("\(saved.medication.name) alındı olarak kaydedildi.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color(.accentContainer), in: .rect(cornerRadius: 16))
                }
                Button { openForm = AppointmentFormTarget(appointmentId: nil, date: selected) } label: {
                    Label { Text("Randevu ekle") } icon: { Image("plus_bold") }
                        .font(.figtree(.headline, .semibold))
                        .foregroundStyle(Color(.onAccent))
                        .frame(minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.top, 8)
        }
        .task(id: saved) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { saved = nil }
        }
        .alert("Yapılamadı. Bir daha dene.", isPresented: $failed) {}
        .sheet(item: $openForm) { target in
            AppointmentEditScreen(
                database: database,
                profileId: profileId,
                appointmentId: target.appointmentId,
                date: target.date,
                alarmPermission: $alarmPermission,
                notificationPermission: $notificationPermission
            )
        }
        .task {
            do {
                for try await value in database.doseTables() {
                    tables = value
                }
            } catch {
                assertionFailure("The calendar's doses could not be read: \(error)")
            }
        }
        .task {
            do {
                for try await rows in database.appointments() {
                    appointments = rows
                }
            } catch {
                assertionFailure("The calendar's appointments could not be read: \(error)")
            }
        }
    }

    private func content(
        gridStart: LocalDate,
        dosesByDay: [LocalDate: [PlannedDose]],
        extrasByDay: [LocalDate: [ExtraDose]],
        appointmentsByDay: [LocalDate: [Appointment]],
        asNeeded: [AsNeededMedication],
        today: LocalDate,
        zone: TimeZone
    ) -> some View {
        let doses = dosesByDay[selected] ?? []
        let extras = extrasByDay[selected] ?? []
        let dayAppointments = appointmentsByDay[selected] ?? []
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                monthHeader(today: today)
                // Day cells already read their full date to VoiceOver.
                HStack(spacing: 0) {
                    ForEach(1...7, id: \.self) { weekday in
                        Text(weekdayName(weekday, short: true)).frame(maxWidth: .infinity)
                    }
                }
                .font(.figtree(.footnote, .medium))
                .foregroundStyle(Color(.secondaryText))
                .accessibilityHidden(true)
                VStack(spacing: 0) {
                    ForEach(0..<6) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<7) { column in
                                let date = gridStart.adding(days: row * 7 + column)
                                DayCell(
                                    date: date,
                                    inMonth: date.month == month.month,
                                    isToday: date == today,
                                    isSelected: date == selected,
                                    mark: dayMark(dosesByDay[date] ?? []),
                                    hasExtra: extrasByDay[date] != nil,
                                    hasAppointment: appointmentsByDay[date] != nil
                                ) { select(date) }
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(selected.display), \(weekdayName(selected.isoWeekday))")
                        .font(.figtree(.headline, .semibold))
                    if !doses.isEmpty {
                        Text(selected > today
                            ? "\(doses.count) doz planlı"
                            : "\(doses.count { $0.status == .taken }) / \(doses.count) doz alındı")
                            .font(.figtree(.subheadline))
                            .foregroundStyle(Color(.secondaryText))
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 4)
                // Above the doses, so a marked day shows it without scrolling.
                ForEach(dayAppointments) { appointment in
                    AppointmentCard(
                        appointment: appointment,
                        time: LocalTime(appointment.startsAt, in: zone).description,
                        canArchive: appointment.dayIn(zone) >= today,
                        onTap: {
                            openForm = AppointmentFormTarget(appointmentId: appointment.id, date: nil)
                        },
                        onArchiveChange: { archived, later in
                            do {
                                _ = try database.setArchived(appointment, archived: archived, later: later)
                            } catch {
                                failed = true
                            }
                        },
                        onDelete: { later in
                            do {
                                if later, let seriesId = appointment.seriesId {
                                    try database.deleteSeries(from: seriesId, startsAt: appointment.startsAt)
                                } else {
                                    try database.delete(appointment)
                                }
                            } catch {
                                failed = true
                            }
                        }
                    )
                }
                if doses.isEmpty && extras.isEmpty {
                    Text("Bu gün için planlı doz yok.").foregroundStyle(Color(.secondaryText))
                }
                ForEach(doses) { DoseRow($0, zone: zone).background(Color(.card), in: .rect(cornerRadius: 20)) }
                if !extras.isEmpty {
                    sectionTitle("Plan dışında alınan dozlar")
                    ForEach(extras) { DoseRow($0, zone: zone).background(Color(.card), in: .rect(cornerRadius: 20)) }
                }
                if selected == today && !asNeeded.isEmpty {
                    sectionTitle("Gerektiğinde alınan ilaçlar")
                    ForEach(asNeeded) { item in
                        AsNeededCard(item: item, zone: zone) { take(item) }
                    }
                }
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.figtree(.headline, .semibold))
            .padding(.top, 12)
            .padding(.bottom, 4)
    }

    private func take(_ item: AsNeededMedication) {
        do {
            saved = ExtraDose(medication: item.medication, event: try database.takeAsNeeded(item))
            AccessibilityNotification.Announcement("\(item.medication.name) alındı olarak kaydedildi.").post()
        } catch {
            failed = true
        }
    }

    private func monthHeader(today: LocalDate) -> some View {
        HStack(spacing: 0) {
            Text(month.monthDisplay)
                .font(.figtree(.title2, .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { move(-1, today: today) } label: {
                Image("arrow_left_bold").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Önceki ay")
            Button { move(1, today: today) } label: {
                Image("arrow_left_bold").rotationEffect(.degrees(180)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Sonraki ay")
        }
        .foregroundStyle(Color(.text))
    }

    private func move(_ months: Int, today: LocalDate) {
        let index = month.year * 12 + month.month - 1 + months
        month = LocalDate(year: index / 12, month: index % 12 + 1, day: 1)
        selected = (today.year, today.month) == (month.year, month.month) ? today : month
    }

    private func select(_ date: LocalDate) {
        selected = date
        month = LocalDate(year: date.year, month: date.month, day: 1)
    }
}

private struct DayCell: View {
    let date: LocalDate
    let inMonth: Bool
    let isToday: Bool
    let isSelected: Bool
    let mark: DoseStatus?
    let hasExtra: Bool
    let hasAppointment: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 2) {
                Text("\(date.day)")
                    .font(.figtree(.body, isToday ? .semibold : .regular))
                    .foregroundStyle(numberColor)
                Color.clear.frame(height: 18).overlay {
                    HStack(spacing: 2) {
                        if let mark {
                            Image(mark.icon).resizable().frame(width: 16, height: 16).foregroundStyle(mark.color)
                        } else if hasExtra {
                            Image("pill_fill").resizable().frame(width: 16, height: 16).foregroundStyle(.tint)
                        }
                        if hasAppointment {
                            Image("calendar_fill").resizable().frame(width: 16, height: 16).foregroundStyle(.tint)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(isSelected ? Color(.accentContainer) : .clear, in: .rect(cornerRadius: 12))
            .overlay {
                if isToday && !isSelected {
                    RoundedRectangle(cornerRadius: 12).stroke(.tint, lineWidth: 1)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            [
                date.display, isToday ? "bugün" : nil, mark?.label,
                hasExtra ? "plan dışında doz alındı" : nil, hasAppointment ? "randevu var" : nil,
            ]
            .compactMap(\.self).joined(separator: ", ")
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var numberColor: Color {
        if isSelected { return Color(.text) }
        if !inMonth { return Color(.secondaryText).opacity(0.45) }
        return isToday ? .accentColor : Color(.text)
    }
}

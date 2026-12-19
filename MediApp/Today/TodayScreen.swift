import AlarmKit
import GRDB
import SwiftUI
import UserNotifications

struct TodayScreen: View {
    let database: AppDatabase
    let profileId: String
    let alarmPermission: AlarmManager.AuthorizationState
    @Binding var notificationPermission: UNAuthorizationStatus
    @State private var tables: DoseTables?
    @State private var appointments: [Appointment]?
    @State private var selected: DoseKey?
    @State private var saved: String?
    @State private var failed = false
    @State private var appointmentSheet: TodayAppointmentSheet?

    var body: some View {
        // Statuses also change with the clock. 30 s is close enough.
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            // Real now, not the tick's date, so a just-saved dose counts for the early warning.
            let now = Date.now
            let zone = TimeZone.current
            let today = LocalDate(now, in: zone)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(weekdayName(today.isoWeekday)), \(today.dayMonthDisplay)")
                        .font(.figtree(.subheadline))
                        .foregroundStyle(Color(.secondaryText))
                    Text("Bugün").font(.figtree(.title, .semibold))
                }
                if let tables {
                    let medications = tables.medications.filter { $0.archivedAt == nil }
                    list(
                        plannedDoses(
                            from: today, to: today, medications: medications, schedules: tables.schedules,
                            events: tables.events, now: now, zone: zone
                        ),
                        asNeeded: asNeededMedications(
                            today: today, medications: medications, schedules: tables.schedules,
                            events: tables.events, now: now
                        ),
                        next: nextDoses(
                            after: today, medications: medications, schedules: tables.schedules,
                            events: tables.events, now: now, zone: zone
                        ),
                        today: today,
                        zone: zone
                    )
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let saved {
                Text(saved)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color(.accentContainer), in: .rect(cornerRadius: 16))
                    .padding(.top, 8)
            }
        }
        .task(id: saved) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { saved = nil }
        }
        .alert("Yapılamadı. Bir daha dene.", isPresented: $failed) {}
        .sheet(item: $appointmentSheet) { sheet in
            switch sheet {
            case .edit(let id):
                AppointmentEditScreen(
                    database: database,
                    profileId: profileId,
                    appointmentId: id,
                    date: nil,
                    alarmPermission: .constant(alarmPermission),
                    notificationPermission: $notificationPermission
                )
            case .all:
                AppointmentsScreen(
                    database: database,
                    profileId: profileId,
                    alarmPermission: .constant(alarmPermission),
                    notificationPermission: $notificationPermission
                )
            }
        }
        .task {
            do {
                for try await value in database.doseTables() {
                    tables = value
                }
            } catch {
                assertionFailure("Today's doses could not be read: \(error)")
            }
        }
        .task {
            do {
                for try await rows in database.appointments() {
                    appointments = rows
                }
            } catch {
                assertionFailure("Today's appointments could not be read: \(error)")
            }
        }
    }

    private func list(
        _ doses: [PlannedDose],
        asNeeded: [AsNeededMedication],
        next: [PlannedDose],
        today: LocalDate,
        zone: TimeZone
    ) -> some View {
        let asking = answeringDose(doses, selected: selected)
        return ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let asking {
                        AnswerCard(dose: asking, zone: zone) { answer(asking, $0) }
                            .id(answerCardID)
                    }
                    if doses.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Bugün için planlı doz yok.")
                            if asNeeded.isEmpty && next.isEmpty {
                                Text("İlaç ekleyince dozları burada görürsün.")
                                    .font(.figtree(.subheadline))
                                    .foregroundStyle(Color(.secondaryText))
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Günün dozları")
                                .font(.figtree(.subheadline, .semibold))
                                .foregroundStyle(Color(.secondaryText))
                            VStack(spacing: 0) {
                                ForEach(doses) { planned in
                                    if planned.id != doses.first?.id { Divider() }
                                    row(planned, zone: zone) {
                                        selected = planned.id
                                        withAnimation { scroll.scrollTo(answerCardID, anchor: .top) }
                                    }
                                }
                            }
                            .background(Color(.card), in: .rect(cornerRadius: 20))
                        }
                    }
                    if !asNeeded.isEmpty || !next.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(asNeeded) { item in
                                AsNeededCard(item: item, zone: zone) { take(item) }
                            }
                            ForEach(next) { NextDoseCard(dose: $0, today: today, zone: zone) }
                        }
                    }
                    appointmentsSection(today: today, zone: zone)
                }
            }
        }
    }

    @ViewBuilder
    private func appointmentsSection(today: LocalDate, zone: TimeZone) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Randevular")
                .font(.figtree(.subheadline, .semibold))
                .foregroundStyle(Color(.secondaryText))
                .accessibilityAddTraits(.isHeader)
            if let appointments {
                let active = appointments.filter { $0.archivedAt == nil }
                let shown = nearest(active, today: today, zone: zone)
                if shown.isEmpty {
                    Text("Yaklaşan randevun yok.")
                }
                ForEach(shown) { appointment in
                    AppointmentCard(
                        appointment: appointment,
                        time: appointmentTime(appointment.startsAt, today: today, zone: zone),
                        canArchive: appointment.dayIn(zone) >= today,
                        onTap: { appointmentSheet = .edit(appointment.id) },
                        onArchiveChange: { archived, later in
                            attempt { _ = try database.setArchived(appointment, archived: archived, later: later) }
                        },
                        onDelete: { later in
                            attempt {
                                if later, let seriesId = appointment.seriesId {
                                    try database.deleteSeries(from: seriesId, startsAt: appointment.startsAt)
                                } else {
                                    try database.delete(appointment)
                                }
                            }
                        }
                    )
                }
            }
            Button { appointmentSheet = .all } label: {
                Text("Tüm randevular")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    @ViewBuilder
    private func row(_ planned: PlannedDose, zone: TimeZone, onSelect: @escaping () -> Void) -> some View {
        let row = DoseRow(planned, zone: zone, reminded: alarmPermission == .authorized)
        if planned.status.answered {
            row
        } else {
            Button(action: onSelect) { row.contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityHint("Üstteki kartta cevaplamak için seçer.")
        }
    }

    private func answer(_ planned: PlannedDose, _ action: DoseAction) {
        do {
            try database.answer([planned], action, source: .app)
            selected = nil
            // The time makes each note new, so a second answer within seconds still shows for its full time.
            note("\(planned.medication.name) (\(LocalTime(planned.dose.at, in: .current))) "
                + (action == .taken ? "alındı" : "atlandı") + " olarak kaydedildi.")
        } catch {
            failed = true
        }
    }

    private func take(_ item: AsNeededMedication) {
        do {
            _ = try database.takeAsNeeded(item)
            note("\(item.medication.name) alındı olarak kaydedildi.")
        } catch {
            failed = true
        }
    }

    private func note(_ text: String) {
        saved = text
        AccessibilityNotification.Announcement(text).post()
    }

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            failed = true
        }
    }
}

private let answerCardID = "answerCard"

private enum TodayAppointmentSheet: Identifiable {
    case edit(String)
    case all

    var id: String {
        switch self {
        case .edit(let id): "edit-\(id)"
        case .all: "all"
        }
    }
}

private struct AnswerCard: View {
    let dose: PlannedDose
    let zone: TimeZone
    let onAnswer: (DoseAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                FormIcon(form: dose.medication.form, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(dose.status.icon).resizable().frame(width: 18, height: 18).accessibilityHidden(true)
                        Text(
                            "\(LocalTime(dose.dose.at, in: zone)) · "
                                + (dose.status == .unmarked ? "işaretlenmedi" : "saati gelmedi")
                        )
                        .font(.figtree(.subheadline, .semibold))
                    }
                    .foregroundStyle(dose.status.color)
                    Text([dose.medication.name, dose.medication.strength].compactMap(\.self).joined(separator: " "))
                        .font(.figtree(.title3, .semibold))
                    Text(dose.dose.schedule.doseDetails)
                        .font(.figtree(.subheadline))
                        .foregroundStyle(Color(.secondaryText))
                }
            }
            .accessibilityElement(children: .combine)
            Text("Bu dozu aldın mı?")
            HStack(spacing: 8) {
                Button { onAnswer(.taken) } label: {
                    Label { Text("Aldım") } icon: { Image("check_circle_fill") }
                        .foregroundStyle(Color(.onAccent))
                        .frame(maxWidth: .infinity)
                }
                Button { onAnswer(.skipped) } label: {
                    Text("Atla")
                        .foregroundStyle(Color(.text))
                        .padding(.horizontal, 24)
                }
                .tint(Color(.secondaryContainer))
            }
            .font(.figtree(.headline, .semibold))
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.card), in: .rect(cornerRadius: 24))
    }
}

private struct NextDoseCard: View {
    let dose: PlannedDose
    let today: LocalDate
    let zone: TimeZone

    var body: some View {
        HStack(spacing: 12) {
            FormIcon(form: dose.medication.form)
            VStack(alignment: .leading, spacing: 2) {
                Text([dose.medication.name, dose.medication.strength].compactMap(\.self).joined(separator: " "))
                    .font(.figtree(.headline, .semibold))
                Text(dayAndTime(dose.dose.at, today: today, zone: zone))
                    .font(.figtree(.subheadline))
                    .foregroundStyle(Color(.secondaryText))
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color(.card), in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }
}

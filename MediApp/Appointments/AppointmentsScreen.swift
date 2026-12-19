import AlarmKit
import GRDB
import SwiftUI
import UserNotifications

struct AppointmentFormTarget: Identifiable {
    let appointmentId: String?
    let date: LocalDate?

    var id: String {
        appointmentId ?? "new-\(date?.description ?? "")"
    }
}

private struct AppointmentListRequest: Equatable {
    let todayStart: Date
    let limits: AppointmentLimits
}

struct AppointmentsScreen: View {
    let database: AppDatabase
    let profileId: String
    @Binding var alarmPermission: AlarmManager.AuthorizationState
    @Binding var notificationPermission: UNAuthorizationStatus
    @Environment(\.dismiss) private var dismiss
    @State private var list: AppointmentList?
    @State private var showPast = false
    @State private var showArchive = false
    @State private var limits = AppointmentLimits()
    @State private var openForm: AppointmentFormTarget?
    @State private var failed = false

    private var request: AppointmentListRequest {
        let zone = TimeZone.current
        return AppointmentListRequest(
            todayStart: LocalDate(Date.now, in: zone).startOfDay(in: zone),
            limits: limits
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let list {
                    content(list)
                }
            }
            .background(Color(.background))
            .navigationTitle("Randevular")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { openForm = AppointmentFormTarget(appointmentId: nil, date: nil) } label: {
                    Label { Text("Randevu ekle") } icon: { Image("plus_bold") }
                        .font(.figtree(.headline, .semibold))
                        .foregroundStyle(Color(.onAccent))
                        .frame(minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 8)
            }
        }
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
        .alert("Yapılamadı. Bir daha dene.", isPresented: $failed) {}
        .task(id: request) {
            do {
                for try await rows in database.appointmentList(todayStart: request.todayStart, limits: request.limits) {
                    list = rows
                }
            } catch {
                assertionFailure("The appointment list could not be read: \(error)")
            }
        }
    }

    private func content(_ list: AppointmentList) -> some View {
        let zone = TimeZone.current
        let today = LocalDate(Date.now, in: zone)
        return VStack(alignment: .leading, spacing: 8) {
            if list.upcoming.total == 0 {
                Text("Yaklaşan randevun yok.")
            }
            ForEach(list.upcoming.rows) { appointment in
                card(appointment, today: today, zone: zone)
            }
            moreButton(list.upcoming) { limits.upcoming += appointmentPageSize }
            if list.past.total > 0 {
                Button(showPast ? "Geçmiş randevuları gizle" : "Geçmiş randevular (\(list.past.total))") {
                    showPast.toggle()
                    limits.past = appointmentPageSize
                }
                .font(.figtree(.headline, .semibold))
                .foregroundStyle(.tint)
                .frame(minHeight: 44)
                if showPast {
                    ForEach(list.past.rows) { appointment in
                        card(appointment, today: today, zone: zone)
                    }
                    moreButton(list.past) { limits.past += appointmentPageSize }
                }
            }
            if list.archived.total > 0 {
                Button(showArchive ? "Arşivi gizle" : "Arşivdeki randevular (\(list.archived.total))") {
                    showArchive.toggle()
                    limits.archived = appointmentPageSize
                }
                .font(.figtree(.headline, .semibold))
                .foregroundStyle(.tint)
                .frame(minHeight: 44)
                if showArchive {
                    ForEach(list.archived.rows) { appointment in
                        card(appointment, today: today, zone: zone)
                    }
                    moreButton(list.archived) { limits.archived += appointmentPageSize }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func moreButton(_ section: AppointmentSection, onMore: @escaping () -> Void) -> some View {
        let remaining = section.total - section.rows.count
        if remaining > 0 {
            Button(action: onMore) {
                Text("Daha fazla göster (kalan \(remaining))")
                    .font(.figtree(.body, .semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private func card(_ appointment: Appointment, today: LocalDate, zone: TimeZone) -> some View {
        AppointmentCard(
            appointment: appointment,
            time: appointmentTime(appointment.startsAt, today: today, zone: zone),
            canArchive: appointment.dayIn(zone) >= today,
            onTap: {
                openForm = AppointmentFormTarget(appointmentId: appointment.id, date: nil)
            },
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

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            failed = true
        }
    }
}

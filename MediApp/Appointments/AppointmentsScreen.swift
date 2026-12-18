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

struct AppointmentsScreen: View {
    let database: AppDatabase
    let profileId: String
    @Binding var alarmPermission: AlarmManager.AuthorizationState
    @Binding var notificationPermission: UNAuthorizationStatus
    @Environment(\.dismiss) private var dismiss
    @State private var appointments: [Appointment]?
    @State private var showPast = false
    @State private var openForm: AppointmentFormTarget?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let appointments {
                    list(appointments)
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
        .task {
            do {
                for try await rows in database.appointments() {
                    appointments = rows
                }
            } catch {
                assertionFailure("The appointment list could not be read: \(error)")
            }
        }
    }

    private func list(_ appointments: [Appointment]) -> some View {
        let zone = TimeZone.current
        let today = LocalDate(Date.now, in: zone)
        let upcoming = appointments.filter { $0.dayIn(zone) >= today }
        let past = appointments.filter { $0.dayIn(zone) < today }
        return VStack(alignment: .leading, spacing: 8) {
            if upcoming.isEmpty {
                Text("Yaklaşan randevun yok.")
            }
            ForEach(upcoming) { appointment in
                card(appointment, today: today, zone: zone)
            }
            if !past.isEmpty {
                Button(showPast ? "Geçmiş randevuları gizle" : "Geçmiş randevular (\(past.count))") {
                    showPast.toggle()
                }
                .font(.figtree(.headline, .semibold))
                .foregroundStyle(.tint)
                .frame(minHeight: 44)
                if showPast {
                    ForEach(past.reversed()) { appointment in
                        card(appointment, today: today, zone: zone)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func card(_ appointment: Appointment, today: LocalDate, zone: TimeZone) -> some View {
        AppointmentCard(
            appointment: appointment,
            time: appointmentTime(appointment.startsAt, today: today, zone: zone)
        ) {
            openForm = AppointmentFormTarget(appointmentId: appointment.id, date: nil)
        }
    }
}

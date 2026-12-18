import AlarmKit
import GRDB
import SwiftUI
import UserNotifications

struct MedicationsScreen: View {
    let database: AppDatabase
    let profileId: String
    @State private var medications: [Medication]?
    @State private var schedules: [String: Schedule] = [:]
    @State private var openForm: FormTarget?
    @State private var showArchive = false
    @State private var lastArchiveChange: Medication?
    @State private var failed = false
    @Binding var alarmPermission: AlarmManager.AuthorizationState
    @Binding var notificationPermission: UNAuthorizationStatus

    var body: some View {
        let active = medications?.filter { $0.archivedAt == nil } ?? []
        let archived = medications?.filter { $0.archivedAt != nil } ?? []
        let reminded = active.contains { medication in
            guard let schedule = schedules[medication.id] else { return false }
            if case .asNeeded = schedule.rule { return false }
            return true
        }
        ScrollView {
            // Not lazy. A lazy stack reused an archived card with its old menu.
            VStack(alignment: .leading, spacing: 8) {
                // Medications only need alarm permission (like Android)
                if reminded && alarmPermission != .authorized {
                    AlarmPermissionCard(permission: $alarmPermission, notificationPermission: $notificationPermission, database: database, kinds: [.alarm])
                }
                if medications != nil && active.isEmpty {
                    Text("Henüz ilaç eklenmedi.")
                    Text("Eklediğin ilaçlar burada listelenir.")
                        .font(.figtree(.subheadline))
                        .foregroundStyle(Color(.secondaryText))
                }
                ForEach(active, content: card)
                if !archived.isEmpty {
                    Button(showArchive ? "Arşivi gizle" : "Arşivdeki ilaçlar (\(archived.count))") {
                        showArchive.toggle()
                    }
                    .font(.figtree(.headline, .semibold))
                    .foregroundStyle(.tint)
                    .frame(minHeight: 44)
                    if showArchive {
                        ForEach(archived, content: card)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .trailing, spacing: 8) {
                if let lastArchiveChange { undoBar(lastArchiveChange) }
                Button { openForm = FormTarget(medicationId: nil) } label: {
                    Label { Text("İlaç ekle") } icon: { Image("plus_bold") }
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
        .task(id: lastArchiveChange) {
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { lastArchiveChange = nil }
        }
        .alert("Yapılamadı. Bir daha dene.", isPresented: $failed) {}
        .sheet(item: $openForm) { target in
            MedicationEditScreen(database: database, profileId: profileId, medicationId: target.medicationId)
        }
        .task {
            let observation = ValueObservation.tracking { db in
                (
                    try Medication
                        .filter(Column("deletedAt") == nil)
                        .order(Column("name").collating(.localizedStandardCompare))
                        .fetchAll(db),
                    try Schedule.filter(Column("deletedAt") == nil).fetchAll(db)
                )
            }
            do {
                for try await (rows, plans) in observation.values(in: database.queue) {
                    medications = rows
                    schedules = Dictionary(plans.map { ($0.medicationId, $0) }) { a, b in
                        a.startDate >= b.startDate ? a : b
                    }
                }
            } catch {
                assertionFailure("The medication list could not be read: \(error)")
            }
        }
    }

    private func card(_ medication: Medication) -> some View {
        Button { openForm = FormTarget(medicationId: medication.id) } label: {
            MedicationCard(medication: medication, schedule: schedules[medication.id])
        }
        .buttonStyle(.plain)
        // Outside the button, or a tap on the menu opens the form.
        .overlay(alignment: .topTrailing) {
            MedicationMenu(
                medication: medication,
                onArchiveChange: { archived in
                    attempt {
                        let saved = try database.setArchived(medication, archived)
                        lastArchiveChange = saved
                        AccessibilityNotification.Announcement(archiveMessage(saved)).post()
                    }
                },
                onDelete: { attempt { try database.delete(medication) } }
            )
            .padding(4)
        }
    }

    private func undoBar(_ change: Medication) -> some View {
        HStack {
            Text(archiveMessage(change)).frame(maxWidth: .infinity, alignment: .leading)
            Button("Geri al") {
                lastArchiveChange = nil
                attempt { _ = try database.setArchived(change, change.archivedAt == nil) }
            }
            .font(.figtree(.headline, .semibold))
            .foregroundStyle(.tint)
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .background(Color(.accentContainer), in: .rect(cornerRadius: 16))
    }

    private func archiveMessage(_ medication: Medication) -> String {
        "\(medication.name) \(medication.archivedAt == nil ? "arşivden çıkarıldı" : "arşive kaldırıldı")."
    }

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            failed = true
        }
    }
}

private struct FormTarget: Identifiable {
    let medicationId: String?

    var id: String {
        medicationId ?? ""
    }
}

private struct MedicationCard: View {
    let medication: Medication
    let schedule: Schedule?

    var body: some View {
        HStack(spacing: 16) {
            Image(medication.form.icon)
                .foregroundStyle(.tint)
                .frame(width: 44, height: 44)
                .background(Color(.accentContainer), in: .circle)
                .accessibilityLabel(medication.form.label)
            VStack(alignment: .leading, spacing: 2) {
                Text([medication.name, medication.strength].compactMap(\.self).joined(separator: " "))
                    .font(.figtree(.headline, .semibold))
                    // Room for the menu button over the corner.
                    .padding(.trailing, 32)
                if let schedule {
                    Text(schedule.summary)
                        .font(.figtree(.subheadline))
                        .foregroundStyle(Color(.secondaryText))
                    if schedule.startDate > .today {
                        Text("\(schedule.startDate.display) tarihinden itibaren")
                            .font(.figtree(.footnote, .medium))
                            .foregroundStyle(.tint)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(minHeight: 72)
        .background(Color(.card), in: .rect(cornerRadius: 20))
        .contentShape(.rect(cornerRadius: 20))
    }
}

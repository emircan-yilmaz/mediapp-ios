import AlarmKit
import GRDB
import SwiftUI

/// The medications on this phone, and the way to add one.
struct MedicationsScreen: View {
    let database: AppDatabase
    let profileId: String
    // nil while the first query runs, so the empty message does not flash before the list.
    @State private var medications: [Medication]?
    @State private var schedules: [String: Schedule] = [:]
    @State private var openForm: FormTarget?
    @State private var showArchive = false
    // The last archive change, offered for undo at the bottom for a while: the card moves out of sight, so say where
    // it went and let a stray tap be taken back.
    @State private var lastArchiveChange: Medication?
    @State private var failed = false
    @State private var alarmPermission = AlarmManager.shared.authorizationState

    var body: some View {
        let active = medications?.filter { $0.archivedAt == nil } ?? []
        let archived = medications?.filter { $0.archivedAt != nil } ?? []
        // The permission is asked for only once there is a dose to remind.
        let reminded = active.contains { medication in
            guard let schedule = schedules[medication.id] else { return false }
            if case .asNeeded = schedule.rule { return false }
            return true
        }
        ScrollView {
            // Not lazy: a lazy stack reused a card moved into the archive with its old menu, still offering "archive".
            VStack(alignment: .leading, spacing: 8) {
                if reminded && alarmPermission != .authorized {
                    AlarmPermissionCard(permission: $alarmPermission, database: database)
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
            // The permission can also be given or taken back in Settings while the app is away.
            for await state in AlarmManager.shared.authorizationUpdates {
                alarmPermission = state
            }
        }
        .task {
            // A new value comes with every change to the tables, wherever it is made.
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
                    // The newest version of each medication's schedule.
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
        // Over the card rather than inside its button, so a tap on it opens the menu and not the form.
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

/// Which medication the form opens; nil adds a new one.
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
                    // Room for the menu button laid over the card's corner; the lines below get the full width.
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

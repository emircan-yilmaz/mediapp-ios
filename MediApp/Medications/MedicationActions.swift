import GRDB
import SwiftUI

nonisolated extension AppDatabase {
    func setArchived(_ medication: Medication, _ archived: Bool) throws -> Medication {
        var saved = medication
        saved.updatedAt = .now
        saved.archivedAt = archived ? saved.updatedAt : nil
        try queue.write { try saved.update($0) }
        return saved
    }

    // Soft delete so sync can pass it to other devices.
    func delete(_ medication: Medication) throws {
        let now = Date.now
        try queue.write { db in
            var marked = medication
            marked.deletedAt = now
            marked.updatedAt = now
            try marked.update(db)
            try Schedule
                .filter(Column("medicationId") == medication.id && Column("deletedAt") == nil)
                .updateAll(db, Column("deletedAt").set(to: now), Column("updatedAt").set(to: now))
        }
    }
}

struct MedicationMenu: View {
    let medication: Medication
    let onArchiveChange: (Bool) -> Void
    let onDelete: () -> Void
    @State private var confirmDelete = false

    var body: some View {
        let archived = medication.archivedAt != nil
        Menu {
            Button { onArchiveChange(!archived) } label: {
                Label(archived ? "Arşivden çıkar" : "Arşive kaldır", image: "archive_fill")
            }
            Button(role: .destructive) { confirmDelete = true } label: {
                Label("İlacı sil", image: "trash_fill")
            }
        } label: {
            Image("dots_three_bold")
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("\(medication.name) için seçenekler")
        .alert("\(medication.name) silinsin mi?", isPresented: $confirmDelete) {
            Button("Sil", role: .destructive, action: onDelete)
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text(
                "İlaç listeden ve takvimden kaldırılır. Artık kullanmıyorsan silmek yerine arşive kaldırabilirsin; "
                    + "geçmiş kayıtları silinmez."
            )
        }
    }
}

import SwiftUI

struct AppointmentCard: View {
    let appointment: Appointment
    let time: String
    let canArchive: Bool
    let onTap: () -> Void
    let onArchiveChange: (Bool, Bool) -> Void
    let onDelete: (Bool) -> Void
    @State private var confirmDelete = false
    @State private var dialog: CardDialog?

    init(
        appointment: Appointment,
        time: String,
        canArchive: Bool = true,
        onTap: @escaping () -> Void,
        onArchiveChange: @escaping (Bool, Bool) -> Void = { _, _ in },
        onDelete: @escaping (Bool) -> Void = { _ in }
    ) {
        self.appointment = appointment
        self.time = time
        self.canArchive = canArchive
        self.onTap = onTap
        self.onArchiveChange = onArchiveChange
        self.onDelete = onDelete
    }

    var body: some View {
        let archived = appointment.archivedAt != nil
        HStack(spacing: 12) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    Image("calendar_fill")
                        .resizable()
                        .frame(width: 24, height: 24)
                        .foregroundStyle(.tint)
                        .frame(width: 44, height: 44)
                        .background(Color(.accentContainer), in: .circle)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(appointment.title)
                            .font(.figtree(.headline, .semibold))
                        Text(time)
                            .font(.figtree(.subheadline))
                        if let location = appointment.location {
                            Text(location)
                                .font(.figtree(.subheadline))
                                .foregroundStyle(Color(.secondaryText))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            Menu {
                if archived || canArchive {
                    Button {
                        if appointment.seriesId == nil {
                            onArchiveChange(!archived, false)
                        } else {
                            dialog = .archive(archived)
                        }
                    } label: {
                        Label(archived ? "Arşivden çıkar" : "Arşive kaldır", image: "archive_fill")
                    }
                }
                Button(role: .destructive) {
                    if appointment.seriesId == nil {
                        confirmDelete = true
                    } else {
                        dialog = .delete
                    }
                } label: {
                    Label("Randevuyu sil", image: "trash_fill")
                }
            } label: {
                Image("dots_three_bold")
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .accessibilityLabel("\(appointment.title) için seçenekler")
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .background(Color(.card), in: .rect(cornerRadius: 20))
        .alert("\(appointment.title) silinsin mi?", isPresented: $confirmDelete) {
            Button("Sil", role: .destructive) { onDelete(false) }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Randevu listeden ve takvimden kaldırılır. Artık gitmeyeceksen silmek yerine arşive kaldırabilirsin; geçmiş kayıtları silinmez.")
        }
        .sheet(item: $dialog) { dialog in
            switch dialog {
            case .delete:
                SeriesActionSheet(
                    title: "\(appointment.title) silinsin mi?",
                    onlyLabel: "Yalnızca bunu sil",
                    laterLabel: "Bunu ve sonrakileri sil",
                    confirmLabel: "Sil",
                    danger: true,
                    onCancel: { self.dialog = nil },
                    onConfirm: { later in
                        self.dialog = nil
                        onDelete(later)
                    }
                )
                .presentationDetents([.height(340), .large])
                .presentationBackground(Color(.background))
            case .archive(let archived):
                SeriesActionSheet(
                    title: archived ? "\(appointment.title) arşivden çıkarılsın mı?" : "\(appointment.title) arşivlensin mi?",
                    onlyLabel: archived ? "Yalnızca bunu arşivden çıkar" : "Yalnızca bunu arşivle",
                    laterLabel: archived ? "Bunu ve sonrakileri arşivden çıkar" : "Bunu ve sonrakileri arşivle",
                    confirmLabel: archived ? "Arşivden çıkar" : "Arşive kaldır",
                    onCancel: { self.dialog = nil },
                    onConfirm: { later in
                        self.dialog = nil
                        onArchiveChange(!archived, later)
                    }
                )
                .presentationDetents([.height(360), .large])
                .presentationBackground(Color(.background))
            }
        }
    }
}

private enum CardDialog: Identifiable {
    case delete
    case archive(Bool)

    var id: String {
        switch self {
        case .delete: "delete"
        case .archive(let archived): "archive-\(archived)"
        }
    }
}

import AlarmKit
import GRDB
import SwiftUI
import UserNotifications

struct AppointmentEditScreen: View {
    let database: AppDatabase
    let profileId: String
    let appointmentId: String?
    let date: LocalDate?
    @Binding var alarmPermission: AlarmManager.AuthorizationState
    @Binding var notificationPermission: UNAuthorizationStatus
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AppointmentDraft?
    // What the form opened with, to ask before leaving with changes.
    @State private var opened: AppointmentDraft?
    @State private var confirmLeave = false
    @State private var confirmDelete = false
    @State private var confirmStopRepeat = false
    @State private var seriesDialog: EditDialog?
    @State private var saved: Appointment?
    @State private var seriesRows: [Appointment] = []
    @State private var showErrors = false
    @State private var busy = false
    @State private var saveFailed = false
    @State private var actionFailed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let draft = Binding($draft) {
                    AppointmentForm(
                        draft: draft,
                        errors: showErrors ? errors : [],
                        seriesEdit: seriesEdit,
                        saved: saved,
                        alarmPermission: $alarmPermission,
                        notificationPermission: $notificationPermission
                    )
                    .padding(16)
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color(.background))
            .navigationTitle(appointmentId == nil ? "Randevu ekle" : "Randevuyu düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") {
                        if draft != opened { confirmLeave = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    if let saved {
                        let archived = saved.archivedAt != nil
                        let canArchive = saved.dayIn(.current) >= LocalDate.today
                        Menu {
                            if archived || canArchive {
                                Button {
                                    if saved.seriesId == nil {
                                        toggleArchive(saved, archived: !archived)
                                    } else {
                                        seriesDialog = .archive(archived)
                                    }
                                } label: {
                                    Label(archived ? "Arşivden çıkar" : "Arşive kaldır", image: "archive_fill")
                                }
                            }
                            Button(role: .destructive) {
                                if saved.seriesId == nil {
                                    confirmDelete = true
                                } else {
                                    seriesDialog = .delete
                                }
                            } label: {
                                Label("Randevuyu sil", image: "trash_fill")
                            }
                        } label: {
                            Image("dots_three_bold")
                                .frame(width: 44, height: 44)
                                .contentShape(.rect)
                        }
                        .accessibilityLabel("\(saved.title) için seçenekler")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if draft != nil { saveBar(fixErrors: showErrors && !errors.isEmpty) }
            }
        }
        .interactiveDismissDisabled()
        .alert("Kaydedilemedi. Bir daha dene.", isPresented: $saveFailed) {}
        .alert("Yapılamadı. Bir daha dene.", isPresented: $actionFailed) {}
        .alert("Kaydetmeden çıkılsın mı?", isPresented: $confirmLeave) {
            Button("Çık", role: .destructive) { dismiss() }
            Button("Düzenlemeye devam et", role: .cancel) {}
        } message: {
            Text("Yaptığın değişiklikler silinir.")
        }
        .alert("\(saved?.title ?? "Randevu") silinsin mi?", isPresented: $confirmDelete) {
            Button("Sil", role: .destructive) {
                if let saved { delete(saved, later: false) }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Randevu listeden ve takvimden kaldırılır. Artık gitmeyeceksen silmek yerine arşive kaldırabilirsin; geçmiş kayıtları silinmez.")
        }
        .alert("Tekrar kapansın mı?", isPresented: $confirmStopRepeat) {
            Button("Tekrarı kapat", role: .destructive) {
                if let saved, let draft { stopRepeat(saved, draft) }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Bu randevu tek kalır, sonraki tekrarlanan randevular silinir.")
        }
        .sheet(item: $seriesDialog) { dialog in
            seriesSheet(dialog)
        }
        .task { load() }
    }

    private var seriesEdit: Bool {
        saved?.seriesId != nil
    }

    private var errors: Set<AppointmentError> {
        draft?.errors(seriesEdit: seriesEdit) ?? []
    }

    @ViewBuilder
    private func seriesSheet(_ dialog: EditDialog) -> some View {
        if let saved {
            switch dialog {
            case .delete:
                SeriesActionSheet(
                    title: "\(saved.title) silinsin mi?",
                    onlyLabel: "Yalnızca bunu sil",
                    laterLabel: "Bunu ve sonrakileri sil",
                    confirmLabel: "Sil",
                    danger: true,
                    onCancel: { seriesDialog = nil },
                    onConfirm: { later in
                        seriesDialog = nil
                        delete(saved, later: later)
                    }
                )
                .presentationDetents([.height(340), .large])
                .presentationBackground(Color(.background))
            case .archive(let archived):
                SeriesActionSheet(
                    title: archived ? "\(saved.title) arşivden çıkarılsın mı?" : "\(saved.title) arşivlensin mi?",
                    onlyLabel: archived ? "Yalnızca bunu arşivden çıkar" : "Yalnızca bunu arşivle",
                    laterLabel: archived ? "Bunu ve sonrakileri arşivden çıkar" : "Bunu ve sonrakileri arşivle",
                    confirmLabel: archived ? "Arşivden çıkar" : "Arşive kaldır",
                    onCancel: { seriesDialog = nil },
                    onConfirm: { later in
                        seriesDialog = nil
                        toggleArchive(saved, archived: !archived, later: later)
                    }
                )
                .presentationDetents([.height(360), .large])
                .presentationBackground(Color(.background))
            case .update:
                SeriesActionSheet(
                    title: "\(saved.title) güncellensin mi?",
                    onlyLabel: "Yalnızca bunu güncelle",
                    laterLabel: "Bunu ve sonrakileri güncelle",
                    confirmLabel: "Kaydet",
                    onCancel: { seriesDialog = nil },
                    onConfirm: { later in
                        seriesDialog = nil
                        saveUpdate(saved, later: later)
                    }
                )
                .presentationDetents([.height(340), .large])
                .presentationBackground(Color(.background))
            }
        }
    }

    private func toggleArchive(_ appointment: Appointment, archived: Bool, later: Bool = false) {
        do {
            saved = try database.setArchived(appointment, archived: archived, later: later)
        } catch {
            actionFailed = true
        }
    }

    private func saveBar(fixErrors: Bool) -> some View {
        VStack(spacing: 8) {
            if fixErrors {
                Text("İşaretli alanları düzelt.").foregroundStyle(Color(.error))
            }
            Button(action: save) {
                Text("Kaydet")
                    .font(.figtree(.headline, .semibold))
                    .foregroundStyle(Color(.onAccent))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(busy)
        }
        .padding(16)
        .background(Color(.background))
    }

    private func load() {
        guard draft == nil else { return }
        defer { opened = draft }
        guard let appointmentId else {
            draft = AppointmentDraft(date: date)
            return
        }
        do {
            let found = try database.queue.read { db in
                try Appointment.filter(Column("id") == appointmentId && Column("deletedAt") == nil).fetchOne(db)
            }
            guard let found else { return dismiss() }
            let rows: [Appointment]
            if let seriesId = found.seriesId {
                rows = try database.series(seriesId)
            } else {
                rows = []
            }
            seriesRows = rows
            saved = found
            draft = draftOf(found, series: rows, zone: .current)
        } catch {
            assertionFailure("The appointment could not be read: \(error)")
            dismiss()
        }
    }

    private func finish(saveFailedOnFailure: Bool = true, _ change: () throws -> Void) {
        guard !busy else { return }
        busy = true
        do {
            try change()
            dismiss()
        } catch {
            busy = false
            if saveFailedOnFailure {
                saveFailed = true
            } else {
                actionFailed = true
            }
        }
    }

    private func save() {
        guard let draft, !busy else { return }
        guard errors.isEmpty else {
            showErrors = true
            return
        }
        if appointmentId == nil {
            finish {
                try database.save(draft.toRows(profileId: profileId, saved: nil, zone: .current, now: .now))
            }
            return
        }
        guard let saved else { return }
        guard saved.seriesId != nil else {
            finish {
                try database.save(draft.toRows(profileId: profileId, saved: saved, zone: .current, now: .now))
            }
            return
        }
        if !draft.repeats {
            if seriesRows.contains(where: { $0.startsAt > saved.startsAt }) {
                confirmStopRepeat = true
            } else {
                stopRepeat(saved, draft)
            }
        } else {
            let repeatChanged = opened.map { $0.everyDays != draft.everyDays || $0.count != draft.count } ?? false
            if repeatChanged {
                saveUpdate(saved, later: true)
            } else {
                seriesDialog = .update
            }
        }
    }

    private func stopRepeat(_ appointment: Appointment, _ draft: AppointmentDraft) {
        guard let seriesId = appointment.seriesId else { return }
        finish {
            let now = Date.now
            var row = draft.toRow(profileId: profileId, saved: appointment, zone: .current, now: now)
            row.seriesId = nil
            try database.replaceSeriesFrom(seriesId: seriesId, from: appointment.startsAt, rows: [row], now: now)
        }
    }

    private func saveUpdate(_ appointment: Appointment, later: Bool) {
        guard let draft, let seriesId = appointment.seriesId else { return }
        finish {
            let now = Date.now
            if later {
                try database.replaceSeriesFrom(
                    seriesId: seriesId, from: appointment.startsAt,
                    rows: draft.toRows(profileId: profileId, saved: appointment, zone: .current, now: now),
                    now: now
                )
            } else {
                try database.save([draft.toRow(profileId: profileId, saved: appointment, zone: .current, now: now)])
            }
        }
    }

    private func delete(_ appointment: Appointment, later: Bool) {
        finish(saveFailedOnFailure: false) {
            if later, let seriesId = appointment.seriesId {
                try database.deleteSeries(from: seriesId, startsAt: appointment.startsAt)
            } else {
                try database.delete(appointment)
            }
        }
    }
}

private enum EditDialog: Identifiable {
    case delete
    case archive(Bool)
    case update

    var id: String {
        switch self {
        case .delete: "delete"
        case .archive(let archived): "archive-\(archived)"
        case .update: "update"
        }
    }
}

private struct AppointmentForm: View {
    @Binding var draft: AppointmentDraft
    let errors: Set<AppointmentError>
    let seriesEdit: Bool
    let saved: Appointment?
    @Binding var alarmPermission: AlarmManager.AuthorizationState
    @Binding var notificationPermission: UNAuthorizationStatus

    var body: some View {
        let zone = TimeZone.current
        let start = draft.start(zone: zone)
        let reminderKinds = Set(draft.reminders.keys)
        let needsAlarm = reminderKinds.contains(.alarm)
        let needsNotification = reminderKinds.contains(.notification)
        VStack(alignment: .leading, spacing: 28) {
            if saved?.archivedAt != nil {
                ArchivedNote()
            }
            if saved?.seriesId != nil {
                Text("Bu, tekrarlanan randevulardan biri. Değiştirirken yalnızca bunu ya da bundan sonrakileri seçebilirsin.")
                    .font(.figtree(.subheadline))
                    .foregroundStyle(Color(.secondaryText))
            }
            FormSection("Randevu") {
                TextInput(
                    label: "Ne randevusu?", text: $draft.title, limit: 100,
                    prompt: "Örneğin göz kontrolü", error: error(.title)
                )
                .textInputAutocapitalization(.sentences)
                TextInput(
                    label: "Yer (isteğe bağlı)", text: $draft.location, limit: 200,
                    prompt: "Örneğin Şehir Hastanesi, 2. kat"
                )
                .textInputAutocapitalization(.sentences)
                TextInput(
                    label: "Not (isteğe bağlı)", text: $draft.notes, limit: 500,
                    prompt: "Örneğin aç karnına git", axis: .vertical
                )
                .textInputAutocapitalization(.sentences)
            }
            FormSection("Ne zaman?") {
                DayField(
                    label: "Gün",
                    day: Binding(get: { draft.date ?? LocalDate.today }, set: { draft.date = $0 }),
                    text: draft.date.map { "\($0.display), \(weekdayName($0.isoWeekday))" } ?? "Seç",
                    onOpen: { if draft.date == nil { draft.date = LocalDate.today } }
                )
                .background(Color(.card), in: .rect(cornerRadius: 20))
                ErrorText(error(.date))
                TimeRow(time: $draft.time)
                ErrorText(error(.time))
                Toggle(isOn: $draft.repeats) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Düzenli tekrarlanıyor")
                        Hint("Aşı ya da fizik tedavi gibi. Her biri ayrı randevu olarak eklenir.")
                    }
                }
                .padding(.vertical, 8)
                if draft.repeats {
                    TextInput(
                        label: "Kaç günde bir?", text: $draft.everyDays, limit: 3, allowed: isDigit,
                        hint: "Haftada bir için 7, dört haftada bir için 28 yaz.", error: error(.everyDays),
                        keyboard: .numberPad
                    )
                    TextInput(
                        label: "Toplam kaç randevu?", text: $draft.count, limit: 3, allowed: isDigit,
                        error: error(.count), keyboard: .numberPad
                    )
                    if let last = draft.lastDate(seriesEdit: seriesEdit) {
                        Text("Son randevu: \(last.display)")
                            .font(.figtree(.subheadline))
                            .foregroundStyle(Color(.secondaryText))
                    }
                }
            }
            FormSection("Hatırlatma") {
                ForEach(ReminderKind.allCases, id: \.self) { kind in
                    VStack(alignment: .leading, spacing: 6) {
                        ReminderRow(
                            kind: kind,
                            minutes: Binding(
                                get: { draft.reminders[kind] },
                                set: { draft.reminders[kind] = $0 }
                            ),
                            start: start,
                            zone: zone
                        )
                        ErrorText(
                            draft.reminderPassed(kind: kind, zone: zone, now: .now)
                                ? "Bu saat geçti, artık haber vermez. Daha kısa bir süre seçebilirsin." : nil
                        )
                    }
                }
                Hint("Alarm, telefon sessizde olsa da çalar. Bildirim, mesaj gibi bir kez gelir.")
                if (needsAlarm || needsNotification) && (needsAlarm ? alarmPermission != .authorized : false || needsNotification ? notificationPermission != .authorized : false) {
                    AlarmPermissionCard(
                        permission: $alarmPermission,
                        notificationPermission: $notificationPermission,
                        database: AppDatabase.shared,
                        kinds: reminderKinds
                    )
                }
            }
        }
        // UTC has no DST gaps, so picks never shift.
        .environment(\.timeZone, .gmt)
    }

    private func error(_ error: AppointmentError) -> String? {
        errors.contains(error) ? error.message(seriesEdit: seriesEdit) : nil
    }
}

private struct TimeRow: View {
    @Binding var time: LocalTime?
    @State private var picking = false

    var body: some View {
        PickRow(label: "Saat", value: time?.description ?? "Seç") {
            if time == nil { time = LocalTime(hour: 10, minute: 0) }
            picking = true
        }
        .popover(isPresented: $picking) {
            let selection = Binding(
                get: { time ?? LocalTime(hour: 10, minute: 0) },
                set: { time = $0 }
            )
            DatePicker("Saat", selection: clock(selection), displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .environment(\.timeZone, .gmt)
                .frame(width: 220)
                .padding(8)
                .presentationCompactAdaptation(.popover)
        }
    }
}

// Minutes; nil for no reminder.
private let reminderChoices: [Int?] = [nil, 15, 30, 60, 2 * 60, 3 * 60, 6 * 60, 12 * 60, 24 * 60]

private struct ReminderRow: View {
    let kind: ReminderKind
    @Binding var minutes: Int?
    let start: Date?
    let zone: TimeZone
    @State private var picking = false

    var body: some View {
        PickRow(label: kind == .alarm ? "Alarm" : "Bildirim", value: reminderLabel(minutes, start: start, zone: zone)) {
            picking = true
        }
        .sheet(isPresented: $picking) {
            NavigationStack {
                ScrollView {
                    ChoiceList(
                        options: reminderChoices,
                        selected: Binding(
                            get: { minutes },
                            set: { minutes = $0; picking = false }
                        ),
                        label: { reminderLabel($0, start: start, zone: zone) }
                    )
                    .padding(16)
                }
                .background(Color(.background))
                .navigationTitle(kind == .alarm ? "Alarm ne kadar önce çalsın?" : "Bildirim ne kadar önce gelsin?")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Kapat") { picking = false }
                    }
                }
            }
            .presentationDetents([.height(620), .large])
            .presentationBackground(Color(.background))
        }
    }
}

private struct PickRow: View {
    let label: String
    let value: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    Text(label)
                    Spacer(minLength: 0)
                    Text(value).foregroundStyle(.tint)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(label)
                    Text(value).foregroundStyle(.tint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(Color(.card), in: .rect(cornerRadius: 20))
    }
}

private extension AppointmentError {
    func message(seriesEdit: Bool) -> String {
        switch self {
        case .title: "Ne randevusu olduğunu yaz."
        case .date: "Günü seç."
        case .time: "Saati seç."
        case .everyDays: "1 ile 365 arasında bir sayı yaz."
        case .count: seriesEdit ? "1 ile 100 arasında bir sayı yaz." : "2 ile 100 arasında bir sayı yaz."
        }
    }
}

private struct ArchivedNote: View {
    var body: some View {
        HStack(spacing: 12) {
            Image("archive_fill")
            Text("Bu randevu arşivde: takvimde görünmez, kayıtları silinmez. Geri almak için sağ üstteki üç noktaya dokun.")
                .font(.figtree(.subheadline))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.accentContainer), in: .rect(cornerRadius: 20))
    }
}

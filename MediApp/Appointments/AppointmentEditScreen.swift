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
    @State private var saved: Appointment?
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
                        adding: appointmentId == nil,
                        saved: saved,
                        onDelete: { confirmDelete = true },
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
        .sheet(isPresented: $confirmDelete) {
            if let saved {
                DeleteAppointmentSheet(
                    appointment: saved,
                    onCancel: { confirmDelete = false },
                    onDelete: { later in
                        confirmDelete = false
                        delete(saved, later: later)
                    }
                )
                .presentationDetents([.height(saved.seriesId == nil ? 240 : 330)])
                .presentationBackground(Color(.background))
            }
        }
        .task { load() }
    }

    private var errors: Set<AppointmentError> {
        draft?.errors() ?? []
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
            saved = found
            draft = draftOf(found, zone: .current)
        } catch {
            assertionFailure("The appointment could not be read: \(error)")
            dismiss()
        }
    }

    private func save() {
        guard let draft, !busy else { return }
        guard errors.isEmpty else {
            showErrors = true
            return
        }
        busy = true
        do {
            var current: Appointment?
            if let appointmentId {
                current = try database.queue.read { db in
                    try Appointment.filter(Column("id") == appointmentId && Column("deletedAt") == nil).fetchOne(db)
                }
                guard current != nil else { return dismiss() }
            }
            try database.save(draft.toRows(profileId: profileId, saved: current, zone: .current, now: .now))
            dismiss()
        } catch {
            busy = false
            saveFailed = true
        }
    }

    private func delete(_ appointment: Appointment, later: Bool) {
        guard !busy else { return }
        busy = true
        do {
            if later, let seriesId = appointment.seriesId {
                try database.deleteSeries(from: seriesId, startsAt: appointment.startsAt)
            } else {
                try database.delete(appointment)
            }
            dismiss()
        } catch {
            busy = false
            actionFailed = true
        }
    }
}

private struct AppointmentForm: View {
    @Binding var draft: AppointmentDraft
    let errors: Set<AppointmentError>
    let adding: Bool
    let saved: Appointment?
    let onDelete: () -> Void
    @Binding var alarmPermission: AlarmManager.AuthorizationState
    @Binding var notificationPermission: UNAuthorizationStatus

    var body: some View {
        let zone = TimeZone.current
        let start = draft.start(zone: zone)
        let reminderKinds = Set(draft.reminders.keys)
        let needsAlarm = reminderKinds.contains(.alarm)
        let needsNotification = reminderKinds.contains(.notification)
        VStack(alignment: .leading, spacing: 28) {
            if saved?.seriesId != nil {
                Text("Bu, tekrallanan randevulardan biri. Değişiklik yalnızca buna uygulanır, diğerleri aynı kalır.")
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
                // A saved appointment stands on its own, so only a new one can repeat.
                if adding {
                    Toggle(isOn: $draft.repeats) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Düzenli tekrarlanıyor")
                            Hint("Aşı ya da fizik tedavi gibi. Her biri ayrı randevu olarak eklenir.")
                        }
                    }
                    .padding(.vertical, 8)
                }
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
                    if let last = draft.lastDate() {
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
            if saved != nil {
                Button(role: .destructive, action: onDelete) {
                    Label { Text("Randevuyu sil") } icon: { Image("trash_fill") }
                        .font(.figtree(.headline, .semibold))
                        .foregroundStyle(Color(.error))
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        // UTC has no DST gaps, so picks never shift.
        .environment(\.timeZone, .gmt)
    }

    private func error(_ error: AppointmentError) -> String? {
        errors.contains(error) ? error.message : nil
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

private struct DeleteAppointmentSheet: View {
    let appointment: Appointment
    let onCancel: () -> Void
    let onDelete: (Bool) -> Void
    @State private var later = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("\(appointment.title) silinsin mi?")
                    .font(.figtree(.title3, .semibold))
                    .accessibilityAddTraits(.isHeader)
                if appointment.seriesId == nil {
                    Text("Randevu listeden ve takvimden kaldırılır.")
                        .font(.figtree(.subheadline))
                        .foregroundStyle(Color(.secondaryText))
                } else {
                    ChoiceList(options: [false, true], selected: $later) {
                        $0 ? "Bunu ve sonrakileri sil" : "Yalnızca bunu sil"
                    }
                }
                HStack(spacing: 12) {
                    Button(action: onCancel) {
                        Text("Vazgeç")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    Button(role: .destructive) { onDelete(later) } label: {
                        Text("Sil")
                            .foregroundStyle(Color(.onAccent))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(.error))
                }
                .controlSize(.large)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private extension AppointmentError {
    var message: String {
        switch self {
        case .title: "Ne randevusu olduğunu yaz."
        case .date: "Günü seç."
        case .time: "Saati seç."
        case .everyDays: "1 ile 365 arasında bir sayı yaz."
        case .count: "2 ile 100 arasında bir sayı yaz."
        }
    }
}

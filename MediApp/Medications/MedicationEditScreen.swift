import GRDB
import SwiftUI

/// Adds a medication when `medicationId` is nil, edits it otherwise.
struct MedicationEditScreen: View {
    let database: AppDatabase
    let profileId: String
    let medicationId: String?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MedicationDraft?
    // The saved rows when editing; nil when adding.
    @State private var medication: Medication?
    @State private var schedule: Schedule?
    // The version before `schedule`, whose end moves with `schedule`'s start.
    @State private var previous: Schedule?
    // The medication's dose answers, which hold the days they were given on to the plan they were given under.
    @State private var events: [DoseEvent] = []
    @State private var showErrors = false
    @State private var busy = false
    @State private var saveFailed = false
    @State private var actionFailed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let draft = Binding($draft) {
                    VStack(alignment: .leading, spacing: 28) {
                        if medication?.archivedAt != nil { ArchivedNote() }
                        DraftForm(
                            draft: draft,
                            errors: showErrors ? errors : [],
                            versioning: versioning,
                            earliestChangeDate: earliestChangeDate,
                            answeredToday: answeredToday,
                            startRange: schedule.map {
                                startRange(of: $0, previous: previous, events: events, zone: .current)
                            } ?? (nil, nil),
                            hasPrevious: previous != nil
                        )
                    }
                    .padding(16)
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color(.background))
            .navigationTitle(medicationId == nil ? "İlaç ekle" : "İlacı düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                if let medication {
                    ToolbarItem(placement: .primaryAction) {
                        // Archiving keeps the form open: the note at the top shows what happened, the same menu
                        // undoes it.
                        MedicationMenu(
                            medication: medication,
                            onArchiveChange: { archived in
                                attempt { self.medication = try database.setArchived(medication, archived) }
                            },
                            onDelete: {
                                attempt {
                                    try database.delete(medication)
                                    dismiss()
                                }
                            }
                        )
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if draft != nil { saveBar(fixErrors: showErrors && !errors.isEmpty) }
            }
        }
        // Swiping the form away would lose what was typed; "Vazgeç" is the way out.
        .interactiveDismissDisabled()
        .alert("Kaydedilemedi. Bir daha dene.", isPresented: $saveFailed) {}
        .alert("Yapılamadı. Bir daha dene.", isPresented: $actionFailed) {}
        .task { load() }
    }

    /// Only a change to the rule or the dose starts a new version, and only when the plan has begun and its start
    /// was not moved past today: such a start moves the whole plan, so "Başlangıç" stays on screen.
    private var versioning: Bool {
        guard let draft, let schedule else { return false }
        return schedule.startDate <= .today && draft.startDate <= .today && draft.planChanged(schedule)
    }

    /// Today's doses of the edited schedule that were already answered, for example from the alarm.
    private var answeredToday: [LocalTime] {
        schedule.map { answeredTimes(of: $0, on: .today, events: events, zone: .current) } ?? []
    }

    /// A day with an answer stays on the old plan, so the new one can begin tomorrow at the soonest.
    private var earliestChangeDate: LocalDate {
        .today.adding(days: answeredToday.isEmpty ? 0 : 1)
    }

    private var errors: Set<DraftError> {
        draft?.errors(versioning: versioning, earliestChangeDate: earliestChangeDate) ?? []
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
        guard let medicationId else {
            draft = MedicationDraft(doseUnit: MedicationForm.tablet.defaultUnit, startDate: .today)
            return
        }
        do {
            let (m, versions, answers) = try database.queue.read { db in
                (
                    try Medication.fetchOne(db, key: medicationId),
                    try Schedule
                        .filter(Column("medicationId") == medicationId && Column("deletedAt") == nil)
                        .order(Column("startDate").desc)
                        .fetchAll(db),
                    try DoseEvent.filter(Column("medicationId") == medicationId).fetchAll(db)
                )
            }
            guard let m else { return dismiss() }
            // Only the newest version is edited; older ones stay as history.
            let s = versions.first
            medication = m
            schedule = s
            previous = versions.dropFirst().first
            events = answers
            draft = s.map {
                let answered = answeredTimes(of: $0, on: .today, events: answers, zone: .current)
                return MedicationDraft(medication: m, schedule: $0, answeredToday: !answered.isEmpty)
            }
                ?? MedicationDraft(
                    name: m.name, strength: m.strength ?? "", form: m.form, doseUnit: m.form.defaultUnit,
                    startDate: .today
                )
        } catch {
            assertionFailure("The medication could not be read: \(error)")
            dismiss()
        }
    }

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            actionFailed = true
        }
    }

    private func save() {
        guard let draft, !busy else { return }
        guard errors.isEmpty else {
            showErrors = true
            return
        }
        // A second tap while the form closes must not save a new medication twice under two ids.
        busy = true
        let (m, schedules) = draft.rows(
            profileId: profileId, medication: medication, schedule: schedule, now: .now, previous: previous
        )
        do {
            // One transaction, so a medication is never saved without its schedule, nor an old plan ended without
            // the new one.
            try database.queue.write { db in
                try m.upsert(db)
                for s in schedules { try s.upsert(db) }
            }
            dismiss()
        } catch {
            busy = false
            saveFailed = true
        }
    }
}

/// The form's fields. `errors` stays empty until the first tap on Save.
private struct DraftForm: View {
    @Binding var draft: MedicationDraft
    let errors: Set<DraftError>
    let versioning: Bool
    let earliestChangeDate: LocalDate
    let answeredToday: [LocalTime]
    /// The days "Başlangıç" can move to; see `startRange(of:previous:events:zone:)`.
    let startRange: (from: LocalDate?, through: LocalDate?)
    let hasPrevious: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            FormSection("İlaç") {
                TextInput(label: "Adı", text: $draft.name, limit: 100, error: error(.name))
                    .textInputAutocapitalization(.sentences)
                TextInput(
                    label: "Güç (isteğe bağlı)", text: $draft.strength, limit: 50, prompt: "Örneğin 500 mg"
                )
                ChipGrid(options: MedicationForm.allCases, isSelected: { draft.form == $0 }, label: \.label) { form in
                    // The unit follows the form unless the user typed their own.
                    if draft.doseUnit.isEmpty || draft.doseUnit == draft.form.defaultUnit {
                        draft.doseUnit = form.defaultUnit
                    }
                    draft.form = form
                }
            }

            FormSection("Ne sıklıkla?") {
                ChoiceList(options: RuleKind.allCases, selected: $draft.kind, label: \.label)
                frequencyFields
            }

            if draft.kind.isTimed {
                FormSection("Saatler") { timeFields }
            }

            FormSection("Doz") {
                HStack(alignment: .top, spacing: 12) {
                    TextInput(
                        label: "Miktar", text: $draft.doseAmount, limit: 7,
                        allowed: { isDigit($0) || $0 == "," || $0 == "." }, error: error(.doseAmount),
                        keyboard: .decimalPad
                    )
                    TextInput(label: "Birim", text: $draft.doseUnit, limit: 32, error: error(.doseUnit))
                }
            }

            FormSection("Tarihler") { dateFields }

            TextInput(
                label: "Kullanım talimatı (isteğe bağlı)", text: $draft.instructions, limit: 200,
                prompt: "Örneğin tok karnına"
            )
            .textInputAutocapitalization(.sentences)
        }
        // The pickers work on Dates. In UTC every day and clock time exists exactly once, so a pick never shifts.
        .environment(\.timeZone, .gmt)
    }

    @ViewBuilder private var frequencyFields: some View {
        switch draft.kind {
        case .daily:
            EmptyView()
        case .weekly:
            ChipGrid(
                options: Array(1...7), isSelected: { draft.weekdays.contains($0) }, label: { weekdayName($0) }
            ) { day in
                if draft.weekdays.remove(day) == nil { draft.weekdays.insert(day) }
            }
            ErrorText(error(.weekdays))
        case .everyNDays:
            TextInput(
                label: "Kaç günde bir?", text: $draft.everyNDays, limit: 3, allowed: isDigit,
                hint: "Sayım başlangıç tarihinden yapılır.", error: error(.everyNDays), keyboard: .numberPad
            )
        case .interval:
            TextInput(
                label: "Kaç saatte bir?", text: $draft.everyHours, limit: 2, allowed: isDigit,
                error: error(.everyHours), keyboard: .numberPad
            )
            DatePicker("İlk doz saati", selection: clock($draft.firstDoseAt), displayedComponents: .hourAndMinute)
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .background(Color(.card), in: .rect(cornerRadius: 20))
            TextInput(
                label: "Günde kaç doz? (isteğe bağlı)", text: $draft.maxDosesPerDay, limit: 2, allowed: isDigit,
                hint: "Boş bırakırsan dozlar geceye de sarkar.", error: error(.maxDosesPerDay), keyboard: .numberPad
            )
            intervalPreview
            // A daily limit keeps the times fixed, so a late dose cannot move the plan.
            if draft.maxDosesPerDay.isEmpty {
                Toggle(isOn: $draft.shiftOnLateDose) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Geç alınırsa sonraki dozlar kaysın")
                        Hint("Antibiyotik gibi ilaçlarda dozlar arasındaki süre korunur.")
                    }
                }
                .padding(.vertical, 8)
            }
        case .asNeeded:
            Hint("Prospektüste ya da doktorunun söylediği sınırları yaz. Boş bırakılan sınır uygulanmaz.")
            TextInput(
                label: "İki doz arası en az (saat)", text: $draft.minHoursBetween, limit: 2, allowed: isDigit,
                error: error(.minHoursBetween), keyboard: .numberPad
            )
            TextInput(
                label: "24 saatte en fazla (doz)", text: $draft.maxPerDay, limit: 2, allowed: isDigit,
                error: error(.maxPerDay), keyboard: .numberPad
            )
        }
    }

    /// "Günlük dozlar: 12:00, 20:00, ertesi gün 04:00", so a dose that falls into the night is seen before saving.
    @ViewBuilder private var intervalPreview: some View {
        let pattern = draft.intervalPattern
        if !pattern.isEmpty {
            let shown = pattern.prefix(6).map { $0.dayOffset == 0 ? "\($0.time)" : "ertesi gün \($0.time)" }
            Hint("Günlük dozlar: " + shown.joined(separator: ", ") + (pattern.count > shown.count ? ", …" : ""))
            if draft.maxDosesPerDay.isEmpty && pattern.contains(where: { $0.time.hour < 6 }) {
                Hint("Gece dozu da var. Gece ilaç almak istemiyorsan günde kaç doz alacağını yaz.")
            }
        }
    }

    /// Each time is a row: tap it to change it, or the cross to remove it.
    @ViewBuilder private var timeFields: some View {
        if !draft.times.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(draft.times.enumerated()), id: \.offset) { i, time in
                    if i > 0 { Divider() }
                    HStack {
                        DatePicker("Saat", selection: clock(timeAt(i)), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        Spacer()
                        Button { draft.times.remove(at: i) } label: {
                            Image("x_bold").frame(width: 44, height: 44).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(time.description) saatini sil")
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 4)
                    .frame(minHeight: 56)
                }
            }
            .background(Color(.card), in: .rect(cornerRadius: 20))
        }
        ErrorText(error(.times))
        if draft.times.count < 12 {
            Button {
                let last = draft.times.max()
                let next = last.map { LocalTime(hour: ($0.hour + 4) % 24, minute: $0.minute) }
                draft.times.append(next ?? LocalTime(hour: 8, minute: 0))
            } label: {
                Label { Text("Saat ekle") } icon: { Image("plus_bold") }
                    .font(.figtree(.headline, .medium))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    @ViewBuilder private var dateFields: some View {
        if versioning, let change = Binding($draft.changeDate) {
            DayField(label: "Bu tarihten itibaren", day: change, from: earliestChangeDate)
                .background(Color(.card), in: .rect(cornerRadius: 20))
            if !answeredToday.isEmpty {
                let times = answeredToday.map(\.description).joined(separator: ", ")
                Hint("Bugün saat \(times) için kaydın var. Yeni plan en erken yarından geçerli olabilir; bu kayıt korunur.")
            }
            Hint("Yeni plan bu tarihten sonraki dozlara uygulanır.")
            ErrorText(error(.changeDate))
        } else {
            DayField(
                label: "Başlangıç", day: $draft.startDate, from: startRange.from,
                through: [draft.endDate, startRange.through].compactMap(\.self).min()
            )
            .background(Color(.card), in: .rect(cornerRadius: 20))
            if hasPrevious { Hint("Önceki plan bu tarihten bir gün önce biter.") }
        }
        let endMin = versioning ? draft.changeDate ?? draft.startDate : draft.startDate
        // One row with or without an end, so the first tap opens the calendar. Not Binding($draft.endDate): that
        // binding stops the app on nil.
        HStack(spacing: 0) {
            DayField(
                label: "Bitiş", day: Binding(get: { draft.endDate ?? endMin }, set: { draft.endDate = $0 }),
                from: endMin, text: draft.endDate == nil ? "Süresiz" : nil,
                // The calendar opens on endMin, and tapping the day it opens on changes nothing; so that day
                // becomes the end as the calendar opens.
                onOpen: { if draft.endDate == nil { draft.endDate = endMin } }
            )
            if draft.endDate != nil {
                Button { draft.endDate = nil } label: {
                    Image("x_bold").frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bitiş tarihini kaldır")
            }
        }
        .padding(.trailing, draft.endDate == nil ? 0 : 4)
        .background(Color(.card), in: .rect(cornerRadius: 20))
        ErrorText(error(.endDate))
    }

    private func error(_ error: DraftError) -> String? {
        errors.contains(error) ? error.message : nil
    }

    // A read past the end gives a stand-in instead of failing: the row of a removed time can redraw once more.
    private func timeAt(_ i: Int) -> Binding<LocalTime> {
        Binding(
            get: { draft.times.indices.contains(i) ? draft.times[i] : LocalTime(hour: 0, minute: 0) },
            set: { if draft.times.indices.contains(i) { draft.times[i] = $0 } }
        )
    }
}

private func clock(_ time: Binding<LocalTime>) -> Binding<Date> {
    Binding(
        get: { LocalDate(year: 2000, month: 1, day: 1).at(time.wrappedValue, in: .gmt) },
        set: { time.wrappedValue = LocalTime($0, in: .gmt) }
    )
}

/// A day as a row: the whole row opens a calendar offering the days from `from` through `through`. The app writes
/// the day itself, as in the list ("8 Ara 2026"); the system's compact picker switched to "8.12.2026" on its own.
private struct DayField: View {
    let label: String
    @Binding var day: LocalDate
    var from: LocalDate?
    var through: LocalDate?
    /// Shown in place of the day, such as "Süresiz" while no end is set.
    var text: String?
    var onOpen: () -> Void = {}
    @State private var picking = false

    var body: some View {
        // The phone's own time zone, unlike the rest of the form, so the calendar marks the right day as today.
        let lower = from?.startOfDay(in: .current) ?? .distantPast
        // Never below `lower`: a range whose ends cross would stop the app.
        let upper = max(lower, through?.startOfDay(in: .current) ?? .distantFuture)
        let selection = Binding(get: { day.startOfDay(in: .current) }, set: { day = LocalDate($0, in: .current) })
        Button {
            onOpen()
            picking = true
        } label: {
            HStack {
                Text(label)
                Spacer()
                Text(text ?? day.display).foregroundStyle(.tint)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $picking) {
            DatePicker(label, selection: selection, in: lower...upper, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.timeZone, .current)
                .frame(width: 320)
                .padding(8)
                .presentationCompactAdaptation(.popover)
        }
        // One tap on a day is enough; the calendar closes by itself.
        .onChange(of: day) { picking = false }
    }
}

private func isDigit(_ c: Character) -> Bool {
    c.isASCII && c.isWholeNumber
}

private struct FormSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.figtree(.headline, .semibold))
                .foregroundStyle(Color(.secondaryText))
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

/// A labelled text field. What is typed or pasted is cut to the backend's length limit and to the `allowed`
/// characters.
private struct TextInput: View {
    let label: String
    @Binding var text: String
    let limit: Int
    var allowed: (Character) -> Bool = { _ in true }
    var prompt: String?
    var hint: String?
    var error: String?
    var keyboard: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.figtree(.subheadline, .medium))
                .accessibilityHidden(true)
            TextField(label, text: $text, prompt: prompt.map { Text($0) })
                .keyboardType(keyboard)
                .padding(.horizontal, 16)
                .frame(minHeight: 56)
                .background(Color(.card), in: .rect(cornerRadius: 16))
                .overlay {
                    if error != nil { RoundedRectangle(cornerRadius: 16).stroke(Color(.error), lineWidth: 2) }
                }
                .onChange(of: text) { _, new in
                    let cleaned = String(new.filter(allowed).prefix(limit))
                    if cleaned != new { text = cleaned }
                }
            if let error {
                ErrorText(error)
            } else if let hint {
                Hint(hint)
            }
        }
    }
}

/// Options as chips that wrap onto as many rows as they need.
private struct ChipGrid<Option: Hashable>: View {
    let options: [Option]
    let isSelected: (Option) -> Bool
    let label: (Option) -> String
    let onTap: (Option) -> Void
    // Wider chips when the phone's text size is larger, so fewer fit on a row and none is cut.
    @ScaledMetric private var chipWidth = 104.0

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: chipWidth), spacing: 8)], spacing: 8) {
            ForEach(options, id: \.self) { option in
                let selected = isSelected(option)
                Button { onTap(option) } label: {
                    Text(label(option))
                        .font(.figtree(.subheadline, .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(selected ? Color(.onAccent) : Color(.text))
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected ? Color.accentColor : Color(.card), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

private struct ArchivedNote: View {
    var body: some View {
        HStack(spacing: 12) {
            Image("archive_fill")
            Text("Bu ilaç arşivde: takvimde görünmez, kayıtları silinmez. Geri almak için sağ üstteki üç noktaya dokun.")
                .font(.figtree(.subheadline))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.accentContainer), in: .rect(cornerRadius: 20))
    }
}

private struct Hint: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text).font(.figtree(.subheadline)).foregroundStyle(Color(.secondaryText))
    }
}

private struct ErrorText: View {
    let text: String?

    init(_ text: String?) {
        self.text = text
    }

    var body: some View {
        if let text {
            Text(text).font(.figtree(.subheadline)).foregroundStyle(Color(.error))
        }
    }
}

private extension DraftError {
    var message: String {
        switch self {
        case .name: "İlacın adını yaz."
        case .times: "En az bir saat ekle."
        case .weekdays: "En az bir gün seç."
        case .everyNDays: "2 ile 365 arasında bir sayı yaz."
        case .everyHours: "1 ile 72 arasında bir sayı yaz."
        case .maxDosesPerDay: "Bu saat aralığında bu kadar doz olmaz; daha az yaz ya da boş bırak."
        case .minHoursBetween: "1 ile 72 arasında bir sayı yaz ya da boş bırak."
        case .maxPerDay: "1 ile 24 arasında bir sayı yaz ya da boş bırak."
        case .doseAmount: "Miktarı yaz, örneğin 1 ya da 0,5."
        case .doseUnit: "Birimi yaz, örneğin tablet ya da ml."
        case .endDate: "Bitiş tarihi, planın başlangıcından önce olamaz."
        case .changeDate: "Değişiklik bu tarihte başlayamaz; daha ileri bir tarih seç."
        }
    }
}

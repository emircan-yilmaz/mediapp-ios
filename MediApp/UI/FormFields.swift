import SwiftUI

func isDigit(_ c: Character) -> Bool {
    c.isASCII && c.isWholeNumber
}

func clock(_ time: Binding<LocalTime>) -> Binding<Date> {
    Binding(
        get: { LocalDate(year: 2000, month: 1, day: 1).at(time.wrappedValue, in: .gmt) },
        set: { time.wrappedValue = LocalTime($0, in: .gmt) }
    )
}

struct FormSection<Content: View>: View {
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

struct TextInput: View {
    let label: String
    @Binding var text: String
    let limit: Int
    var allowed: (Character) -> Bool = { _ in true }
    var prompt: String?
    var hint: String?
    var error: String?
    var keyboard: UIKeyboardType = .default
    var axis: Axis = .horizontal

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.figtree(.subheadline, .medium))
                .accessibilityHidden(true)
            TextField(label, text: $text, prompt: prompt.map { Text($0) }, axis: axis)
                .keyboardType(keyboard)
                .lineLimit(axis == .vertical ? 3...6 : 1...1)
                .padding(.horizontal, 16)
                .padding(.vertical, axis == .vertical ? 12 : 0)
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

// Own row, the compact DatePicker switched to "8.12.2026" by itself.
struct DayField: View {
    let label: String
    @Binding var day: LocalDate
    var from: LocalDate?
    var through: LocalDate?
    var text: String?
    var onOpen: () -> Void = {}
    @State private var picking = false

    var body: some View {
        // Phone's zone, unlike the form's UTC, so the calendar marks the right today.
        // The API refuses other years.
        let lower = (from ?? LocalDate(year: 2000, month: 1, day: 1)).startOfDay(in: .current)
        // A reversed range crashes.
        let upper = max(lower, (through ?? LocalDate(year: 2100, month: 12, day: 31)).startOfDay(in: .current))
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
        .onChange(of: day) { picking = false }
    }
}

struct Hint: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text).font(.figtree(.subheadline)).foregroundStyle(Color(.secondaryText))
    }
}

struct ErrorText: View {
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

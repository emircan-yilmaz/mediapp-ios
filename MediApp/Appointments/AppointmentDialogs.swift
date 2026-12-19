import SwiftUI

struct SeriesActionSheet: View {
    let title: String
    let onlyLabel: String
    let laterLabel: String
    let confirmLabel: String
    var danger = false
    let onCancel: () -> Void
    let onConfirm: (Bool) -> Void
    @State private var later = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(title)
                    .font(.figtree(.title3, .semibold))
                    .accessibilityAddTraits(.isHeader)
                ChoiceList(options: [false, true], selected: $later) {
                    $0 ? laterLabel : onlyLabel
                }
                HStack(spacing: 12) {
                    Button(action: onCancel) {
                        Text("Vazgeç")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    Button(role: danger ? .destructive : nil) { onConfirm(later) } label: {
                        Text(confirmLabel)
                            .foregroundStyle(Color(.onAccent))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(danger ? Color(.error) : Color.accentColor)
                }
                .controlSize(.large)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

import SwiftUI

struct ProfileScreen: View {
    @Binding var themeMode: ThemeMode

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Görünüm")
                .font(.figtree(.callout, .medium))
                .foregroundStyle(Color(.secondaryText))
            VStack(spacing: 0) {
                ForEach(ThemeMode.allCases, id: \.self) { mode in
                    if mode != ThemeMode.allCases.first { Divider() }
                    // The whole row is the touch target, so nobody has to aim for the check mark.
                    Button { themeMode = mode } label: {
                        HStack {
                            Text(mode.label)
                            Spacer()
                            if mode == themeMode {
                                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 56)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(mode == themeMode ? .isSelected : [])
                }
            }
            .background(Color(.card), in: .rect(cornerRadius: 20))
        }
    }
}

private extension ThemeMode {
    var label: String {
        switch self {
        case .system: "Telefonla aynı"
        case .light: "Açık"
        case .dark: "Koyu"
        }
    }
}

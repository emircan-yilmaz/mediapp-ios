import SwiftUI

struct ProfileScreen: View {
    @Binding var themeMode: ThemeMode

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Görünüm")
                .font(.figtree(.callout, .medium))
                .foregroundStyle(Color(.secondaryText))
            ChoiceList(options: ThemeMode.allCases, selected: $themeMode, label: \.label)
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

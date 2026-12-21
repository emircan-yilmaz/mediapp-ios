import SwiftUI

struct ProfileScreen: View {
    @Binding var themeMode: ThemeMode
    let account: Account
    let sync: Sync

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                AccountSection(account: account, sync: sync)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Görünüm")
                        .font(.figtree(.callout, .medium))
                        .foregroundStyle(Color(.secondaryText))
                    ChoiceList(options: ThemeMode.allCases, selected: $themeMode, label: \.label)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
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

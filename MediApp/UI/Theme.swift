import SwiftUI

// Colors are in Assets.xcassets, each with a light and a dark value; Color(.background) picks the one in use.

enum ThemeMode: String, CaseIterable {
    case system, light, dark

    /// nil follows the phone's setting.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension Font {
    /// Figtree at the size of a system text style, so it grows with the phone's text size setting.
    static func figtree(_ style: TextStyle, _ weight: Weight = .regular) -> Font {
        // The default sizes of the system styles, before the text size setting scales them.
        let size: CGFloat = switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        default: 11
        }
        let name = switch weight {
        case .medium: "Figtree-Medium"
        case .semibold: "Figtree-SemiBold"
        default: "Figtree-Regular"
        }
        return .custom(name, size: size, relativeTo: style)
    }
}

import SwiftUI

struct FormIcon: View {
    let form: MedicationForm
    var size: CGFloat = 40

    var body: some View {
        Image(form.icon)
            .resizable()
            .frame(width: size * 0.6, height: size * 0.6)
            .foregroundStyle(.tint)
            .frame(width: size, height: size)
            .background(Color(.accentContainer), in: .rect(cornerRadius: size / 3))
            .accessibilityHidden(true)
    }
}

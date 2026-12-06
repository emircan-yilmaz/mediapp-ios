import SwiftUI

/// Options where exactly one is chosen, one per row.
struct ChoiceList<Option: Hashable>: View {
    let options: [Option]
    @Binding var selected: Option
    let label: (Option) -> String

    var body: some View {
        VStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                if option != options.first { Divider() }
                // The whole row is the touch target, so nobody has to aim for the check mark.
                Button { selected = option } label: {
                    HStack {
                        Text(label(option))
                        Spacer()
                        if option == selected {
                            Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 56)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == selected ? .isSelected : [])
            }
        }
        .background(Color(.card), in: .rect(cornerRadius: 20))
    }
}

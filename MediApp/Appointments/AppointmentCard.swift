import SwiftUI

struct AppointmentCard: View {
    let appointment: Appointment
    let time: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image("calendar_fill")
                    .resizable()
                    .frame(width: 24, height: 24)
                    .foregroundStyle(.tint)
                    .frame(width: 44, height: 44)
                    .background(Color(.accentContainer), in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(appointment.title)
                        .font(.figtree(.headline, .semibold))
                    Text(time)
                        .font(.figtree(.subheadline))
                    if let location = appointment.location {
                        Text(location)
                            .font(.figtree(.subheadline))
                            .foregroundStyle(Color(.secondaryText))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .background(Color(.card), in: .rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

import SwiftUI

/// Green success badge with a white check (c07, c09). Decorative: the title under it carries the message.
struct CheckmarkCircle: View {
    var diameter: CGFloat = 96

    var body: some View {
        Image.checkmark
            .font(.system(size: diameter * 0.42, weight: .bold))
            .foregroundStyle(Color.white)
            .frame(width: diameter, height: diameter)
            .background {
                Circle()
                    .fill(Color.success.shadow(.inner(color: .white.opacity(0.6), radius: 0.6, x: 0, y: 1)))
                    .shadow(color: Color.success.opacity(0.35), radius: 17.5, x: 0, y: 14)
            }
            .accessibilityHidden(true)
    }
}

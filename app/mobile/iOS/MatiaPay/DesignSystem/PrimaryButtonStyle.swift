import SwiftUI

/// Height of the full-width buttons: 54, or 60 on customer-facing merchant screens (m07).
enum AppButtonSize: Sendable {
    case regular, large

    var height: CGFloat { self == .large ? 60 : 54 }
    var text: AppText { self == .large ? .buttonLarge : .button }
}

/// The solid orange capsule. A `Label` gives it a leading icon: `Label { Text("Charge") } icon: { Image.faceScan }`.
/// While loading it shows a spinner, keeps its colour and ignores taps.
struct PrimaryButtonStyle: ButtonStyle {
    var size = AppButtonSize.regular
    var isLoading = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isActive = isEnabled || isLoading
        configuration.label
            .labelStyle(ButtonLabelStyle())
            .appText(size.text)
            .lineLimit(1)
            .opacity(isLoading ? 0 : 1)
            .overlay {
                if isLoading {
                    Spinner(tint: .white, track: .white.opacity(0.3))
                }
            }
            .foregroundStyle(isActive ? Color.white : Color.disabledLabel)
            .padding(.horizontal, AppLayout.margin)
            .frame(maxWidth: .infinity, minHeight: size.height)
            .background {
                if isActive {
                    Capsule()
                        .fill(Color.accentButton
                            .shadow(.inner(color: .white.opacity(0.5), radius: 0.6, x: 0, y: 1))
                            .shadow(.inner(color: .black.opacity(0.12), radius: 3.5, x: 0, y: -2)))
                        .shadow(color: Color.accent.opacity(0.28), radius: 14, x: 0, y: 10)
                } else {
                    Capsule().fill(Color.disabledFill)
                }
            }
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(.capsule)
            .allowsHitTesting(!isLoading)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }

    static func primary(_ size: AppButtonSize = .regular, isLoading: Bool = false) -> PrimaryButtonStyle {
        PrimaryButtonStyle(size: size, isLoading: isLoading)
    }
}

/// Icon (24 pt box) + title with an 8 pt gap, for the full-width buttons.
struct ButtonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.iconBox(24)
            configuration.title
        }
    }
}

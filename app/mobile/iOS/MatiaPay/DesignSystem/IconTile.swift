import SwiftUI

/// Tinted rounded square with an icon (or a step number) at the start of a row.
struct IconTile: View {
    enum Size: CGFloat, Sendable {
        /// 38 pt, icon 20: list rows.
        case regular = 38
        /// 44 pt, icon 24: the mode options of s01.
        case medium = 44
        /// 52 pt, icon 28: the merchant row of the c08 sheet.
        case large = 52

        var radius: CGFloat {
            switch self {
            case .regular: 11
            case .medium: 12
            case .large: 15
            }
        }

        var icon: CGFloat {
            switch self {
            case .regular: 20
            case .medium: 24
            case .large: 28
            }
        }
    }

    enum Tone: Sendable {
        case accent, success
    }

    private let icon: Image?
    private let number: Int?
    private let size: Size
    private let tone: Tone

    init(_ icon: Image, size: Size = .regular, tone: Tone = .accent) {
        self.icon = icon
        self.number = nil
        self.size = size
        self.tone = tone
    }

    /// Step number tile ("1", "2", "3" on c07).
    init(number: Int) {
        self.icon = nil
        self.number = number
        self.size = .regular
        self.tone = .accent
    }

    var body: some View {
        ZStack {
            if let icon {
                icon.iconBox(size.icon)
                    .foregroundStyle(tone == .success ? Color.success : Color.accent)
            } else if let number {
                Text(number, format: .number).appText(.headline, .accentText)
            }
        }
        .frame(width: size.rawValue, height: size.rawValue)
        .background(
            tone == .success ? Color.success.opacity(0.12) : Color.accentTint,
            in: RoundedRectangle(cornerRadius: size.radius, style: .continuous)
        )
        .accessibilityHidden(icon != nil)
    }
}

/// Tinted circle with an accent icon at the top of a popup: 72 with a 36 pt icon (s01), 92 with the 92 pt art (m02).
struct IconCircle: View {
    let icon: Image
    var diameter: CGFloat = 72
    var iconSize: CGFloat = 36

    var body: some View {
        icon.iconBox(iconSize)
            .foregroundStyle(Color.accent)
            .frame(width: diameter, height: diameter)
            .background(Color.accentTint, in: .circle)
            .accessibilityHidden(true)
    }
}

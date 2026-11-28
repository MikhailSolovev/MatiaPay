import SwiftUI

/// Small status label of a payment row: "Paid", "Declined", "Refunded".
struct StatusChip: View {
    enum Tone: Sendable {
        /// Paid.
        case success
        /// Declined.
        case error
        /// Refunded, waiting and any other neutral state.
        case neutral
    }

    private let title: String
    private let tone: Tone

    init(_ title: String, tone: Tone) {
        self.title = title
        self.tone = tone
    }

    var body: some View {
        Text(title)
            .appText(.chip, textColor)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var textColor: Color {
        switch tone {
        case .success: .successText
        case .error: .errorText
        case .neutral: .neutralChipText
        }
    }

    private var fill: Color {
        switch tone {
        case .success: .success.opacity(0.12)
        case .error: .error.opacity(0.10)
        case .neutral: .ink.opacity(0.07)
        }
    }
}

import SwiftUI

/// Determinate ring that starts at 12 o'clock and runs clockwise. It fills its frame, so a non-square frame
/// gives an ellipse; m03 uses 132 x 132. Defaults are the camera colours. The selfie screen (c05) draws
/// `ProgressTicks` instead.
/// VoiceOver reads the value as a percentage; add `.accessibilityLabel` to say what it measures.
struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat = 6
    var tint = Color.accentOnDark
    var track = Color.ringTrackOnDark

    /// `progress` limited to 0...1.
    var fraction: Double { min(max(progress, 0), 1) }

    var body: some View {
        ZStack {
            RingShape().stroke(track, lineWidth: lineWidth)
            RingShape()
                .trim(from: 0, to: fraction)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        }
        .padding(lineWidth / 2)
        .accessibilityElement()
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}

/// An ellipse whose path starts at the top, so `trim` grows clockwise from 12 o'clock without rotating the shape.
private struct RingShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addArc(center: .zero, radius: 1, startAngle: .degrees(-90), endAngle: .degrees(270), clockwise: false)
        }
        .applying(CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: rect.width / 2, y: rect.height / 2))
    }
}

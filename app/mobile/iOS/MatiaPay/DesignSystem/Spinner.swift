import SwiftUI

/// Indeterminate spinner: a track circle and a turning 30 % arc. Defaults are the light one of m06;
/// on camera screens pass `tint: .white, track: .ringTrackOnDark` (m04: size 34, line 4).
/// Hidden from VoiceOver: the text next to it says what is happening.
struct Spinner: View {
    var size: CGFloat = 24
    var lineWidth: CGFloat = 3
    var tint = Color.accent
    var track = Color.accentTrack
    @State private var isTurning = false

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: 0.3)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(isTurning ? 270 : -90))
        }
        .padding(lineWidth / 2)
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { isTurning = true }
        }
        .accessibilityHidden(true)
    }
}

import SwiftUI

/// The progress of the selfie check (c05), drawn as Face ID draws its own: ticks round the face that grow and
/// take the button colour, clockwise from 12 o'clock. It fills its frame. The ticks stand `depth` deep inside
/// it, so the opening for the face is the frame inset by `depth`.
/// VoiceOver reads the value as a percentage; add `.accessibilityLabel` to say what it measures.
struct ProgressTicks: View, Animatable {
    /// From the opening to the outer end of a done tick: the gap, the tick, half its round cap.
    static let depth: CGFloat = 20.5

    var progress: Double
    var count = 90
    var tint = Color.accentButton
    var pending = Color.white.opacity(0.4)

    private static let gap: CGFloat = 6
    private static let pendingLength: CGFloat = 7
    private static let doneLength: CGFloat = 13
    private static let width: CGFloat = 3

    /// The ticks grow one after another when `progress` is animated. Not on the main actor: `Animatable` is not.
    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// `progress` limited to 0...1.
    var fraction: Double { min(max(progress, 0), 1) }

    var body: some View {
        Canvas { context, size in
            let done = fraction * Double(count)
            let stroke = StrokeStyle(lineWidth: Self.width, lineCap: .round)
            for (index, tick) in Self.ticks(count, in: size).enumerated() {
                // 0 for a pending tick, 1 for a done one, in between for the one that grows now.
                let grown = min(max(done - Double(index), 0), 1)
                let length = Self.pendingLength + (Self.doneLength - Self.pendingLength) * grown
                var path = Path()
                path.move(to: CGPoint(x: tick.x + tick.dx * Self.gap, y: tick.y + tick.dy * Self.gap))
                path.addLine(to: CGPoint(x: tick.x + tick.dx * (Self.gap + length), y: tick.y + tick.dy * (Self.gap + length)))
                context.stroke(path, with: .color(grown > 0 ? tint : pending), style: stroke)
            }
        }
        .accessibilityElement()
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }

    /// Where each tick leaves the opening and which way it points: `count` points on the ellipse, the same
    /// distance apart along it (equal angles would crowd the ticks at the top and bottom of a tall oval).
    static func ticks(_ count: Int, in size: CGSize) -> [(x: Double, y: Double, dx: Double, dy: Double)] {
        let a = Double(size.width / 2 - depth), b = Double(size.height / 2 - depth)
        guard a > 0, b > 0, count > 0 else { return [] }
        let steps = count * 40
        func angle(_ step: Int) -> Double { -.pi / 2 + 2 * .pi * Double(step) / Double(steps) }
        func point(_ step: Int) -> (x: Double, y: Double) { (a * cos(angle(step)), b * sin(angle(step))) }

        // The length of the ellipse up to every step.
        var lengths = [0.0]
        for step in 1...steps {
            let (from, to) = (point(step - 1), point(step))
            lengths.append(lengths[step - 1] + hypot(to.x - from.x, to.y - from.y))
        }

        var ticks: [(x: Double, y: Double, dx: Double, dy: Double)] = []
        var step = 0
        for index in 0..<count {
            while lengths[step] < lengths[steps] * Double(index) / Double(count) { step += 1 }
            // The outward normal of the ellipse at this point.
            let (normalX, normalY) = (b * cos(angle(step)), a * sin(angle(step)))
            let normal = hypot(normalX, normalY)
            ticks.append((Double(size.width) / 2 + point(step).x, Double(size.height) / 2 + point(step).y, normalX / normal, normalY / normal))
        }
        return ticks
    }
}

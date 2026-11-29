import SwiftUI
import Testing
import UIKit

@testable import MatiaPay

@Suite struct DesignSystemTests {
    // Red, green, blue and alpha as 0...255.
    private static let hexCases: [(Color, [Int])] = [
        (Color(hex: 0xFF5000), [255, 80, 0, 255]),
        (Color(hex: 0x121416), [18, 20, 22, 255]),
        (Color(hex: 0xFFFFFF), [255, 255, 255, 255]),
        // Bits above the low 24 are ignored.
        (Color(hex: 0xAB16_A34A), [22, 163, 74, 255]),
        (Color(hex: 0x0A1216, opacity: 0.2), [10, 18, 22, 51]),
    ]

    @Test(arguments: hexCases)
    func hexColourHasItsChannels(color: Color, expected: [Int]) {
        var (red, green, blue, alpha) = (CGFloat.zero, CGFloat.zero, CGFloat.zero, CGFloat.zero)
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)

        #expect([red, green, blue, alpha].map { Int(($0 * 255).rounded()) } == expected)
    }

    @Test(arguments: [(-0.5, 0.0), (0.0, 0.0), (0.4, 0.4), (1.0, 1.0), (1.7, 1.0)])
    @MainActor func progressRingLimitsItsProgress(progress: Double, expected: Double) {
        #expect(ProgressRing(progress: progress).fraction == expected)
    }

    /// On the tall oval of c05 the ticks start at 12 o'clock, point outwards, and are evenly apart.
    @Test @MainActor func progressTicksAreEvenlySpacedFromTheTop() {
        let ticks = ProgressTicks.ticks(90, in: CGSize(width: 317, height: 397))
        #expect(ticks.count == 90)
        #expect(abs(ticks[0].x - 158.5) < 0.01 && abs(ticks[0].y - 20.5) < 0.01)
        #expect(abs(ticks[0].dx) < 0.01 && abs(ticks[0].dy + 1) < 0.01)
        // Clockwise: the next one is to the right.
        #expect(ticks[1].x > ticks[0].x)
        let gaps = (0..<90).map { hypot(ticks[($0 + 1) % 90].x - ticks[$0].x, ticks[($0 + 1) % 90].y - ticks[$0].y) }
        #expect(gaps.max()! - gaps.min()! < 0.5)
    }

    @Test(arguments: [
        (IconTile.Size.regular, CGFloat(11), CGFloat(20)),
        (IconTile.Size.medium, CGFloat(12), CGFloat(24)),
        (IconTile.Size.large, CGFloat(15), CGFloat(28)),
    ])
    func iconTileSizesFollowTheDesign(size: IconTile.Size, radius: CGFloat, icon: CGFloat) {
        #expect([size.radius, size.icon] == [radius, icon])
    }
}

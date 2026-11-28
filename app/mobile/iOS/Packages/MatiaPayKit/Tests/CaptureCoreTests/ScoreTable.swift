import CaptureCore
import CaptureFixtures
import Foundation
import Testing

/// Prints the score of every sign for every synthetic hand: `PRINT_SCORES=1 swift test --filter scoreTable`.
@Test func scoreTable() {
  guard ProcessInfo.processInfo.environment["PRINT_SCORES"] != nil else { return }
  var tilted = SyntheticHand.victory
  tilted.rotation = 60
  let hands: [(String, SyntheticHand)] = [
    ("thumb up", .thumbUp), ("victory", .victory), ("open palm", .openPalm), ("pointing up", .pointingUp),
    ("fist", .fist), ("three fingers", .threeFingers), ("four fingers", .fourFingers), ("relaxed", .relaxed),
    ("victory tilted 60", tilted),
  ]
  for (name, hand) in hands {
    let scores = GestureClassifier.scores(hand.pose)
    let row = HandGesture.allCases.map { String(format: "%.2f", scores[$0] ?? -1) }.joined(separator: "  ")
    print("SCORES \(name.padding(toLength: 18, withPad: " ", startingAt: 0)) \(row)")
  }
}

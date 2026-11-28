import CoreGraphics
import Foundation

/// The gestures of the payment challenge. Raw values are the numbers of
/// `matiapay.client.merchant.payments.v1.Gesture`, so `Matiapay_Client_Merchant_Payments_V1_Gesture(rawValue:)` maps both ways.
/// Not called `Gesture`: SwiftUI has a `Gesture` of its own, and every screen imports both.
public enum HandGesture: Int, Sendable, CaseIterable {
  case thumbUp = 1
  case victory = 2
  case openPalm = 3
  case pointingUp = 4
}

/// The 21 hand joints of Vision's `HumanHandPoseObservation.JointName`, under the same case names.
public enum HandJoint: String, Sendable, CaseIterable {
  case wrist
  case thumbCMC, thumbMP, thumbIP, thumbTip
  case indexMCP, indexPIP, indexDIP, indexTip
  case middleMCP, middlePIP, middleDIP, middleTip
  case ringMCP, ringPIP, ringDIP, ringTip
  case littleMCP, littlePIP, littleDIP, littleTip
}

/// One detected hand.
public struct HandPose: Sendable, Equatable {
  /// Upright image, pixels, origin bottom-left (y grows UP, as Vision reports). Both axes in the same unit:
  /// normalised 0..1 coordinates must be multiplied by the image width and height first.
  public var joints: [HandJoint: CGPoint]
  /// The lowest confidence of its joints, 0..1.
  public var confidence: Double

  public init(joints: [HandJoint: CGPoint], confidence: Double) {
    self.joints = joints
    self.confidence = confidence
  }
}

/// Rule-based gesture recognition over hand joints.
///
/// Every rule is a membership 0..1 (0.5 = on the boundary); a gesture's score is the weakest of its rules.
/// Rules use only ratios of distances and the angle to "up", so the score does not change with the hand's
/// size, position, or left/right (a mirrored hand scores the same).
public enum GestureClassifier {
  /// A gesture counts as seen in one frame at or above this score.
  public static let recognisedAt = 0.5
  /// Joints Vision is less sure of than this are treated as missing.
  public static let minConfidence = 0.3

  /// The best gesture of the hand, when its score reaches `recognisedAt`.
  public static func classify(_ hand: HandPose) -> (gesture: HandGesture, score: Double)? {
    guard let best = scores(hand).max(by: { $0.value < $1.value }), best.value >= recognisedAt else { return nil }
    return (best.key, best.value)
  }

  /// The score of every gesture, 0..1. Empty when a joint is missing or the hand is not seen well enough.
  public static func scores(_ hand: HandPose) -> [HandGesture: Double] {
    guard hand.confidence >= minConfidence, hand.joints.count == HandJoint.allCases.count else { return [:] }
    let p = hand.joints
    func at(_ joint: HandJoint) -> CGPoint { p[joint]! }

    // Hand size: every distance below is divided by it.
    let palm = distance(at(.wrist), at(.middleMCP))
    guard palm > 0 else { return [:] }

    /// How straight and how long a finger looks: 1 = stretched out, 0 = folded.
    func extended(_ mcp: HandJoint, _ pip: HandJoint, _ dip: HandJoint, _ tip: HandJoint) -> Double {
      let chord = distance(at(mcp), at(tip))
      let path = distance(at(mcp), at(pip)) + distance(at(pip), at(dip)) + distance(at(dip), at(tip))
      guard path > 0 else { return 0 }
      // A straight finger has chord == path; a relaxed one about 0.9; a folded one below 0.6.
      // The length rule catches a folded finger seen end-on, where the chain is too short to judge.
      return min(ramp(chord / path, 0.88, 0.98), ramp(chord / palm, 0.35, 0.55))
    }
    func curled(_ mcp: HandJoint, _ pip: HandJoint, _ dip: HandJoint, _ tip: HandJoint) -> Double {
      let chord = distance(at(mcp), at(tip))
      let path = distance(at(mcp), at(pip)) + distance(at(pip), at(dip)) + distance(at(dip), at(tip))
      guard path > 0 else { return 0 }
      return max(1 - ramp(chord / path, 0.55, 0.80), 1 - ramp(chord / palm, 0.30, 0.45))
    }

    let indexOut = extended(.indexMCP, .indexPIP, .indexDIP, .indexTip)
    let middleOut = extended(.middleMCP, .middlePIP, .middleDIP, .middleTip)
    let ringOut = extended(.ringMCP, .ringPIP, .ringDIP, .ringTip)
    let littleOut = extended(.littleMCP, .littlePIP, .littleDIP, .littleTip)
    let indexIn = curled(.indexMCP, .indexPIP, .indexDIP, .indexTip)
    let middleIn = curled(.middleMCP, .middlePIP, .middleDIP, .middleTip)
    let ringIn = curled(.ringMCP, .ringPIP, .ringDIP, .ringTip)
    let littleIn = curled(.littleMCP, .littlePIP, .littleDIP, .littleTip)

    // The thumb sticks out: straight, and its tip away from the knuckle of the index finger.
    let thumbChord = distance(at(.thumbCMC), at(.thumbTip))
    let thumbPath = distance(at(.thumbCMC), at(.thumbMP)) + distance(at(.thumbMP), at(.thumbIP)) + distance(at(.thumbIP), at(.thumbTip))
    let thumbOut = thumbPath > 0
      ? min(ramp(thumbChord / thumbPath, 0.80, 0.92), ramp(distance(at(.thumbTip), at(.indexMCP)) / palm, 0.30, 0.50))
      : 0

    /// 1 when the direction a -> b points up within 30 degrees, 0 beyond `limit` degrees.
    func pointsUp(_ a: CGPoint, _ b: CGPoint, limit: Double) -> Double {
      1 - ramp(angleFromUp(a, b), 30, limit)
    }
    let thumbUp = pointsUp(at(.thumbCMC), at(.thumbTip), limit: 75)
    let indexUp = pointsUp(at(.indexMCP), at(.indexTip), limit: 75)
    // Victory and open palm only must not hang down: a sign shown sideways still counts.
    let fingersNotDown = pointsUp(at(.wrist), at(.middleMCP), limit: 120)

    return [
      .thumbUp: min(thumbOut, thumbUp, indexIn, middleIn, ringIn, littleIn),
      .pointingUp: min(indexOut, indexUp, middleIn, ringIn, littleIn),
      .victory: min(indexOut, middleOut, ringIn, littleIn, fingersNotDown),
      .openPalm: min(indexOut, middleOut, ringOut, littleOut, thumbOut, fingersNotDown),
    ]
  }
}

/// 0 at or below `from`, 1 at or above `to`, linear in between.
func ramp(_ x: Double, _ from: Double, _ to: Double) -> Double {
  min(max((x - from) / (to - from), 0), 1)
}

func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
  hypot(Double(b.x - a.x), Double(b.y - a.y))
}

/// Degrees between the direction a -> b and straight up (+y), 0...180.
func angleFromUp(_ a: CGPoint, _ b: CGPoint) -> Double {
  abs(atan2(Double(b.x - a.x), Double(b.y - a.y))) * 180 / .pi
}

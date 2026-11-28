import CaptureCore
import CoreGraphics
import Foundation

/// A flat 2D model of a hand, in centimetres: wrist at the origin, fingers up, palm to the camera.
/// For unit tests, and for the scripted analysis that drives the gesture screen in the simulator,
/// where there is neither a camera nor a hand.
public enum Finger: Sendable {
  /// Bends at the knuckle, the middle joint and the last joint, in degrees.
  case extended, relaxed, curled

  var bends: (Double, Double, Double) {
    switch self {
    case .extended: (0, 0, 0)
    case .relaxed: (25, 45, 20)
    case .curled: (70, 100, 70)
    }
  }
}

public enum Thumb: Sendable { case out, tucked }

public struct SyntheticHand: Sendable {
  public var thumb = Thumb.tucked
  public var index = Finger.curled
  public var middle = Finger.curled
  public var ring = Finger.curled
  public var little = Finger.curled
  /// Degrees, counter-clockwise, around the wrist.
  public var rotation = 0.0
  public var mirrored = false
  /// Picture units per centimetre, and where the wrist is.
  public var scale = 1.0
  public var offset = CGPoint.zero
  public var confidence = 0.9

  public init(
    thumb: Thumb = .tucked, index: Finger = .curled, middle: Finger = .curled, ring: Finger = .curled, little: Finger = .curled,
    rotation: Double = 0
  ) {
    self.thumb = thumb
    self.index = index
    self.middle = middle
    self.ring = ring
    self.little = little
    self.rotation = rotation
  }

  /// The hand showing `gesture`.
  public init(_ gesture: HandGesture) {
    self = switch gesture {
    case .thumbUp: .thumbUp
    case .victory: .victory
    case .openPalm: .openPalm
    case .pointingUp: .pointingUp
    }
  }

  public var pose: HandPose {
    var joints: [HandJoint: CGPoint] = [.wrist: .zero]

    func chain(from start: CGPoint, direction: Double, lengths: [Double], bends: [Double]) -> [CGPoint] {
      var points: [CGPoint] = []
      var at = start
      var heading = direction
      for (length, bend) in zip(lengths, bends) {
        heading -= bend
        at = CGPoint(x: at.x + length * cos(heading * .pi / 180), y: at.y + length * sin(heading * .pi / 180))
        points.append(at)
      }
      return points
    }

    let fingers: [(Finger, [HandJoint], CGPoint, Double, [Double])] = [
      (index, [.indexMCP, .indexPIP, .indexDIP, .indexTip], CGPoint(x: -2.6, y: 9.0), 98, [4.0, 2.4, 1.8]),
      (middle, [.middleMCP, .middlePIP, .middleDIP, .middleTip], CGPoint(x: -0.6, y: 9.5), 90, [4.5, 2.8, 1.9]),
      (ring, [.ringMCP, .ringPIP, .ringDIP, .ringTip], CGPoint(x: 1.3, y: 9.1), 82, [4.1, 2.6, 1.9]),
      (little, [.littleMCP, .littlePIP, .littleDIP, .littleTip], CGPoint(x: 3.0, y: 8.2), 70, [3.2, 1.9, 1.7]),
    ]
    for (state, names, knuckle, direction, lengths) in fingers {
      let (mcp, pip, dip) = state.bends
      joints[names[0]] = knuckle
      let rest = chain(from: knuckle, direction: direction, lengths: lengths, bends: [mcp, pip, dip])
      for (name, point) in zip(names.dropFirst(), rest) { joints[name] = point }
    }

    let base = CGPoint(x: -2.6, y: 2.6)
    joints[.thumbCMC] = base
    let thumbPoints = thumb == .out
      ? chain(from: base, direction: 140, lengths: [4.2, 3.2, 2.6], bends: [0, 0, 0])
      : chain(from: base, direction: 80, lengths: [4.2, 3.2, 2.6], bends: [0, 60, 60])
    for (name, point) in zip([HandJoint.thumbMP, .thumbIP, .thumbTip], thumbPoints) { joints[name] = point }

    let angle = rotation * .pi / 180
    joints = joints.mapValues { p in
      let x = (mirrored ? -p.x : p.x), y = p.y
      return CGPoint(
        x: (x * cos(angle) - y * sin(angle)) * scale + offset.x,
        y: (x * sin(angle) + y * cos(angle)) * scale + offset.y
      )
    }
    return HandPose(joints: joints, confidence: confidence)
  }

  // The four signs of the challenge, and what is not one.
  public static let thumbUp = SyntheticHand(thumb: .out, rotation: -50)
  public static let victory = SyntheticHand(index: .extended, middle: .extended)
  public static let openPalm = SyntheticHand(thumb: .out, index: .extended, middle: .extended, ring: .extended, little: .extended)
  public static let pointingUp = SyntheticHand(index: .extended)
  public static let fist = SyntheticHand()
  public static let threeFingers = SyntheticHand(index: .extended, middle: .extended, ring: .extended)
  public static let fourFingers = SyntheticHand(index: .extended, middle: .extended, ring: .extended, little: .extended)
  public static let relaxed = SyntheticHand(thumb: .out, index: .relaxed, middle: .relaxed, ring: .relaxed, little: .relaxed)
}

import Foundation

/// What frame selection knows about one analysed frame. `id` is the caller's handle to the picture.
public struct FrameScore: Sendable, Equatable {
  public var id: Int
  public var faceCount: Int
  /// Of the single face: Vision capture quality 0..1, and its pose in degrees.
  public var quality: Double
  public var yaw: Double
  public var pitch: Double
  public var hasDepth: Bool
  /// Score of the asked gesture in this frame, 0 when it is not shown.
  public var gestureScore: Double

  public init(id: Int, faceCount: Int = 1, quality: Double, yaw: Double = 0, pitch: Double = 0, hasDepth: Bool = false, gestureScore: Double = 0) {
    self.id = id
    self.faceCount = faceCount
    self.quality = quality
    self.yaw = yaw
    self.pitch = pitch
    self.hasDepth = hasDepth
    self.gestureScore = gestureScore
  }

  /// "Sharpest, most frontal": capture quality, lowered as the face turns away (full weight within 5 degrees, none at 30).
  public var faceScore: Double {
    faceCount == 1 ? quality * (1 - ramp(max(abs(yaw), abs(pitch)), 5, 30)) : 0
  }
}

/// Picks the 2-3 frames of `PaymentEvidence` while frames stream in, keeping at most three alive:
/// camera buffers come from a small pool, a caller that hoards them stalls the camera.
public struct PaymentFramePicker: Sendable {
  /// The frames still in the running. The caller drops every picture whose id is not in here.
  public private(set) var kept: [FrameScore] = []

  public init() {}

  public mutating func offer(_ frame: FrameScore) {
    // The backend refuses a frame without exactly one face.
    guard frame.faceCount == 1 else { return }
    var pool = kept + [frame]
    /// The highest-scoring frame left in the pool; of two equal ones the earlier, so the result does not depend on arrival order.
    func take(_ score: (FrameScore) -> Double, where allowed: (FrameScore) -> Bool) -> FrameScore? {
      guard let winner = pool.filter(allowed).max(by: { (score($0), -$0.id) < (score($1), -$1.id) }) else { return nil }
      pool.removeAll { $0.id == winner.id }
      return winner
    }
    // 1. the best face frame that has a depth map: the one the backend matches and checks for depth;
    // 2. the frame that shows the gesture best: evidence for a dispute (product decision 0004);
    // 3. a second face frame.
    let face = take(\.faceScore, where: \.hasDepth)
    let gesture = take(\.gestureScore, where: { $0.gestureScore > 0 })
    let spare = take(\.faceScore, where: { _ in true })
    kept = [face, gesture, spare].compactMap(\.self)
  }

  /// Frame ids in the order of `PaymentEvidence.frames`: the first one carries the depth map.
  /// nil until there are a face frame with depth and one more frame (the contract wants 2-3).
  public var selection: [Int]? {
    guard kept.count >= 2, kept[0].hasDepth else { return nil }
    return kept.map(\.id)
  }
}

/// The head-turn check of the enrolment selfie (screen c05): look straight, turn the head to the asked side,
/// look straight again. Keeps the best frame of each part, at most three alive.
public struct HeadTurnCheck: Sendable {
  public enum Side: Sendable { case left, right }
  /// What the person is asked to do now.
  public enum Step: Int, Sendable, Equatable { case lookStraight, turn, lookStraightAgain, done }

  /// |yaw| at or below this is "straight"; at or above `turnedAt` is "turned". Degrees.
  public static let straightWithin = 10.0
  public static let turnedAt = 20.0
  /// Frames turned further than this are not kept: the backend must still find the face and pass it as live.
  public static let keepTurnedUpTo = 35.0
  public static let minQuality = 0.3

  /// 0...1 for the ring of the screen: a third per step, moving with the head inside a step. It never goes
  /// back while the same check runs.
  public private(set) var progress = 0.0
  /// Where the head is: straight, turned, straight again. A part ends on the frame that starts the next one;
  /// that frame is judged again there.
  private var phase = Step.lookStraight
  private let sign: Double
  private var straight: FrameScore?
  private var turned: FrameScore?
  private var straightAgain: FrameScore?

  /// `yawSignOfLeft`: the sign Vision gives yaw when the person turns their head to their own left, in the
  /// upright, unmirrored picture.
  // shortcut: +1 was measured with Vision on a Mac on one photo (faces turned to the picture's left edge read
  // negative, and a person's own left is the picture's right); confirm on a real iPhone, a wrong sign makes "left" mean right.
  public init(side: Side, yawSignOfLeft: Double = 1) {
    sign = side == .left ? yawSignOfLeft : -yawSignOfLeft
  }

  public mutating func feed(_ frame: FrameScore) {
    // Nobody, or a second person: start over, we cannot tell whose head turned.
    guard frame.faceCount == 1 else {
      self = HeadTurnCheck(sign: sign)
      return
    }
    let yaw = frame.yaw * sign
    let good = frame.quality >= Self.minQuality
    func better(_ old: FrameScore?) -> Bool { good && frame.quality > (old?.quality ?? 0) }

    let isStraight = abs(yaw) <= Self.straightWithin

    if phase == .lookStraight {
      if isStraight, better(straight) { straight = frame }
      if straight != nil, yaw >= Self.turnedAt { phase = .turn }
    }
    if phase == .turn {
      if (Self.turnedAt...Self.keepTurnedUpTo).contains(yaw), better(turned) { turned = frame }
      if turned != nil, isStraight { phase = .lookStraightAgain }
    }
    if phase == .lookStraightAgain, isStraight, good {
      straightAgain = frame
      phase = .done
    }

    // Inside a step the ring follows the head for 90 % of the step; the rest comes when its frame is kept.
    let within: Double = switch step {
    case .lookStraight, .done: 0
    case .turn: ramp(yaw, 0, Self.turnedAt)
    case .lookStraightAgain: 1 - ramp(abs(yaw), Self.straightWithin, Self.turnedAt)
    }
    progress = max(progress, (Double(step.rawValue) + 0.9 * within) / 3)
  }

  /// The next move is asked for as soon as the frame of this one is kept, not when the head has already
  /// made it: a person who looks straight is told to turn. The frames still follow the head, so a sharper
  /// straight frame is taken until the head is turned.
  public var step: Step {
    switch phase {
    case .lookStraight: straight == nil ? .lookStraight : .turn
    case .turn: turned == nil ? .turn : .lookStraightAgain
    case .lookStraightAgain, .done: phase
    }
  }

  public var kept: [FrameScore] { [straight, turned, straightAgain].compactMap(\.self) }

  /// Frame ids in the order of `SubmitSelfieRequest.frames`, once the check is done.
  public var selection: [Int]? { phase == .done ? kept.map(\.id) : nil }

  private init(sign: Double) { self.sign = sign }
}

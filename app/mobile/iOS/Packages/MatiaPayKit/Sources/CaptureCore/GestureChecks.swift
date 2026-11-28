import CoreGraphics
import Foundation

/// One detected face, in the same coordinate space as `HandPose` (upright image, pixels, origin bottom-left).
public struct FaceReading: Sendable, Equatable {
  public var box: CGRect
  /// Degrees. 0 = looking at the camera.
  public var yaw: Double
  public var pitch: Double
  public var roll: Double
  /// Vision's face capture quality, 0..1 (sharpness, light, pose). 0 when not measured.
  public var quality: Double

  public init(box: CGRect, yaw: Double = 0, pitch: Double = 0, roll: Double = 0, quality: Double = 0) {
    self.box = box
    self.yaw = yaw
    self.pitch = pitch
    self.roll = roll
    self.quality = quality
  }
}

/// What the app tells the payer about where they stand (research 3.4: "step closer / alone").
public enum FaceFraming: Sendable, Equatable {
  case good
  case noFace
  /// The backend refuses a frame with more than one face, whoever is in front.
  case severalFaces
  case tooFar
  case tooClose
  /// The face touches the edge of the picture.
  case cutOff
}

public enum PresenceCheck {
  /// Face width as a share of the picture width. Below `minFaceWidth` the face has too few pixels;
  /// above `maxFaceWidth` the liveness model, trained on a window 2.7 to 4 times the face, sees too little around it.
  // shortcut: both limits are guesses, calibrate on real captures together with the backend thresholds.
  public static let minFaceWidth = 0.18
  public static let maxFaceWidth = 0.50

  public static func framing(faces: [FaceReading], imageSize: CGSize) -> FaceFraming {
    guard let face = faces.first else { return .noFace }
    guard faces.count == 1 else { return .severalFaces }
    let share = Double(face.box.width / imageSize.width)
    if share < minFaceWidth { return .tooFar }
    if share > maxFaceWidth { return .tooClose }
    let picture = CGRect(origin: .zero, size: imageSize)
    return picture.contains(face.box) ? .good : .cutOff
  }

  /// Research 3.4, "hand belongs to the same person": the hand is next to the face and about as far
  /// from the camera as the face is (a hand is the size of a face; a much bigger or smaller one is
  /// somebody else's, nearer or farther).
  // shortcut: judged from sizes in the picture; upgrade to the depth map (hand depth vs face depth) if this lets cheats through.
  public static func handBelongsToFace(_ hand: HandPose, _ face: FaceReading) -> Bool {
    guard let wrist = hand.joints[.wrist], let knuckle = hand.joints[.middleMCP], face.box.width > 0 else { return false }
    let faceWidth = Double(face.box.width)
    let palm = distance(wrist, knuckle) / faceWidth
    let away = distance(knuckle, CGPoint(x: face.box.midX, y: face.box.midY)) / faceWidth
    return (0.4...1.3).contains(palm) && away <= 2.5
  }
}

/// Decides, frame after frame, whether the payer showed the gesture the server asked for.
/// The caller owns the clock (the time window and the retries of research 3.4).
public struct GestureGate: Sendable {
  public enum State: Sendable, Equatable {
    /// Not one face in the picture: show the framing hint.
    case waitingForFace(FaceFraming)
    /// One face, no hand showing a gesture next to it yet.
    case waitingForGesture
    /// The right gesture is held; `progress` is 0..1 of the frames needed.
    case holding(progress: Double)
    /// A different gesture was held just as long: abort and show the prompt again.
    case wrongGesture(HandGesture)
    /// Done. `score` is the mean score over the held frames: send it as `gesture_score`.
    case accepted(score: Double)
  }

  public let expected: HandGesture
  /// Consecutive analysed frames the gesture must be held for (about 0.4 s at 12 analysed frames per second).
  public let framesNeeded: Int
  /// Score of the asked gesture in the frame fed last, 0 when the payer did not show it there: for frame selection.
  public private(set) var lastFrameScore = 0.0
  private var streak: (gesture: HandGesture, scores: [Double])?

  public init(expected: HandGesture, framesNeeded: Int = 5) {
    self.expected = expected
    self.framesNeeded = framesNeeded
  }

  public mutating func feed(faces: [FaceReading], hands: [HandPose], imageSize: CGSize) -> State {
    lastFrameScore = 0
    let framing = PresenceCheck.framing(faces: faces, imageSize: imageSize)
    guard framing == .good, let face = faces.first else {
      streak = nil
      return .waitingForFace(framing)
    }

    // The payer's hand only: a gesture from a hand that is not theirs is ignored, not counted as wrong.
    let seen = hands
      .filter { PresenceCheck.handBelongsToFace($0, face) }
      .compactMap(GestureClassifier.classify)
      .max { $0.score < $1.score }
    guard let seen else {
      streak = nil
      return .waitingForGesture
    }

    if seen.gesture == expected { lastFrameScore = seen.score }

    if streak?.gesture == seen.gesture {
      streak?.scores.append(seen.score)
    } else {
      streak = (seen.gesture, [seen.score])
    }
    let scores = streak!.scores
    guard scores.count >= framesNeeded else {
      return seen.gesture == expected ? .holding(progress: Double(scores.count) / Double(framesNeeded)) : .waitingForGesture
    }
    return seen.gesture == expected ? .accepted(score: scores.reduce(0, +) / Double(scores.count)) : .wrongGesture(seen.gesture)
  }
}

import CaptureCore
import CaptureFixtures
import CoreGraphics
import Testing

@Suite struct GestureClassifierTests {
  static let signs: [(HandGesture, SyntheticHand)] = [
    (.thumbUp, .thumbUp), (.victory, .victory), (.openPalm, .openPalm), (.pointingUp, .pointingUp),
  ]

  @Test(arguments: 0..<4) func recognisesEachSign(_ i: Int) throws {
    let (gesture, hand) = Self.signs[i]
    let seen = try #require(GestureClassifier.classify(hand.pose))
    #expect(seen.gesture == gesture)
    #expect(seen.score >= 0.8)
    // No other sign reaches the line.
    #expect(GestureClassifier.scores(hand.pose).filter { $0.value >= GestureClassifier.recognisedAt }.count == 1)
  }

  @Test(arguments: 0..<4, [-25.0, 25.0]) func toleratesARotatedHand(_ i: Int, _ degrees: Double) throws {
    var (gesture, hand) = Self.signs[i]
    hand.rotation += degrees
    #expect(GestureClassifier.classify(hand.pose)?.gesture == gesture)
  }

  @Test(arguments: 0..<4) func leftAndRightHandsScoreTheSameAtAnySize(_ i: Int) throws {
    var (gesture, hand) = Self.signs[i]
    let score = try #require(GestureClassifier.classify(hand.pose)).score
    hand.mirrored = true
    // The mirror image of a hand tilted one way is tilted the other way.
    hand.rotation = -hand.rotation
    hand.scale = 37
    hand.offset = CGPoint(x: 700, y: 400)
    let other = try #require(GestureClassifier.classify(hand.pose))
    #expect(other.gesture == gesture)
    #expect(abs(other.score - score) < 1e-9)
  }

  @Test func refusesWhatIsNotASign() {
    var thumbDown = SyntheticHand.thumbUp
    thumbDown.rotation += 180
    var pointingSideways = SyntheticHand.pointingUp
    pointingSideways.rotation = 90
    var palmDown = SyntheticHand.openPalm
    palmDown.rotation = 180

    for hand in [SyntheticHand.fist, .threeFingers, .fourFingers, .relaxed, thumbDown, pointingSideways, palmDown] {
      #expect(GestureClassifier.classify(hand.pose) == nil, "\(hand)")
    }
  }

  @Test func refusesAHandItCannotSeeWell() {
    var unsure = SyntheticHand.victory
    unsure.confidence = 0.2
    #expect(GestureClassifier.classify(unsure.pose) == nil)

    var partial = SyntheticHand.victory.pose
    partial.joints[.littleTip] = nil
    #expect(GestureClassifier.classify(partial) == nil)
  }
}

@Suite struct PresenceCheckTests {
  let image = CGSize(width: 1080, height: 1440)
  /// A face 300 px wide in the middle of the picture.
  let face = FaceReading(box: CGRect(x: 390, y: 700, width: 300, height: 300))

  /// A hand 20 px per centimetre (palm 190 px, 0.63 of the face), its wrist at `wrist`.
  func hand(_ sign: SyntheticHand = .victory, wrist: CGPoint, scale: Double = 20) -> HandPose {
    var hand = sign
    hand.scale = scale
    hand.offset = wrist
    return hand.pose
  }

  @Test func framing() {
    #expect(PresenceCheck.framing(faces: [face], imageSize: image) == .good)
    #expect(PresenceCheck.framing(faces: [], imageSize: image) == .noFace)
    #expect(PresenceCheck.framing(faces: [face, face], imageSize: image) == .severalFaces)
    #expect(PresenceCheck.framing(faces: [FaceReading(box: CGRect(x: 500, y: 700, width: 100, height: 100))], imageSize: image) == .tooFar)
    #expect(PresenceCheck.framing(faces: [FaceReading(box: CGRect(x: 200, y: 400, width: 700, height: 700))], imageSize: image) == .tooClose)
    #expect(PresenceCheck.framing(faces: [FaceReading(box: CGRect(x: -50, y: 700, width: 300, height: 300))], imageSize: image) == .cutOff)
  }

  @Test func handBelongsToTheFaceNextToIt() {
    // Next to the cheek.
    #expect(PresenceCheck.handBelongsToFace(hand(wrist: CGPoint(x: 850, y: 500)), face))
    // In the far corner of the picture: more than 2.5 face widths away.
    #expect(!PresenceCheck.handBelongsToFace(hand(wrist: CGPoint(x: 100, y: 20), scale: 14), FaceReading(box: CGRect(x: 760, y: 1100, width: 300, height: 300))))
    // Held right in front of the lens: three times the size a hand next to this face has.
    #expect(!PresenceCheck.handBelongsToFace(hand(wrist: CGPoint(x: 850, y: 300), scale: 60), face))
    // Of somebody standing behind: a third of it.
    #expect(!PresenceCheck.handBelongsToFace(hand(wrist: CGPoint(x: 850, y: 700), scale: 6), face))
  }

  @Test func gateAcceptsTheAskedSignHeldForFiveFrames() {
    var gate = GestureGate(expected: .victory)
    let victory = hand(wrist: CGPoint(x: 850, y: 500))

    #expect(gate.feed(faces: [], hands: [victory], imageSize: image) == .waitingForFace(.noFace))
    #expect(gate.feed(faces: [face], hands: [], imageSize: image) == .waitingForGesture)
    for frame in 1...4 {
      #expect(gate.feed(faces: [face], hands: [victory], imageSize: image) == .holding(progress: Double(frame) / 5))
    }
    guard case .accepted(let score) = gate.feed(faces: [face], hands: [victory], imageSize: image) else {
      Issue.record("not accepted")
      return
    }
    #expect(score == GestureClassifier.classify(victory)?.score)
    #expect((0.5...1).contains(score))
  }

  @Test func gateStartsOverWhenTheSignIsDropped() {
    var gate = GestureGate(expected: .victory)
    let victory = hand(wrist: CGPoint(x: 850, y: 500))
    for _ in 1...4 { _ = gate.feed(faces: [face], hands: [victory], imageSize: image) }
    #expect(gate.feed(faces: [face], hands: [hand(.fist, wrist: CGPoint(x: 850, y: 500))], imageSize: image) == .waitingForGesture)
    #expect(gate.feed(faces: [face], hands: [victory], imageSize: image) == .holding(progress: 0.2))
  }

  @Test func gateReportsAnotherSignHeldAsLong() {
    var gate = GestureGate(expected: .victory)
    let palm = hand(.openPalm, wrist: CGPoint(x: 850, y: 500))
    for _ in 1...4 {
      #expect(gate.feed(faces: [face], hands: [palm], imageSize: image) == .waitingForGesture)
    }
    #expect(gate.feed(faces: [face], hands: [palm], imageSize: image) == .wrongGesture(.openPalm))
  }

  @Test func gateIgnoresAHandThatIsNotThePayers() {
    var gate = GestureGate(expected: .victory)
    let strangers = hand(wrist: CGPoint(x: 850, y: 300), scale: 60)
    for _ in 1...6 {
      #expect(gate.feed(faces: [face], hands: [strangers], imageSize: image) == .waitingForGesture)
    }
  }
}

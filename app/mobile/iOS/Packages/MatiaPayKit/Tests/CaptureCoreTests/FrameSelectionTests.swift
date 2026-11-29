import CaptureCore
import Testing

@Suite struct PaymentFramePickerTests {
  @Test func picksBestFaceWithDepthFirstThenTheGestureFrame() {
    var picker = PaymentFramePicker()
    let frames = [
      FrameScore(id: 1, quality: 0.5, hasDepth: true, gestureScore: 0.6),
      FrameScore(id: 2, quality: 0.9, yaw: 25, hasDepth: true),              // sharp but turned away
      FrameScore(id: 3, quality: 0.8, hasDepth: true, gestureScore: 0.7),    // the best face
      FrameScore(id: 4, quality: 0.95, hasDepth: false, gestureScore: 0.9),  // no depth: cannot be first
      FrameScore(id: 5, faceCount: 2, quality: 1, hasDepth: true, gestureScore: 1), // two faces: never sent
      FrameScore(id: 6, quality: 0.7, hasDepth: true, gestureScore: 0.2),
    ]
    for frame in frames {
      picker.offer(frame)
      #expect(picker.kept.count <= 3)
    }
    // Best face with depth, the frame showing the gesture best, then the next best face.
    #expect(picker.selection == [3, 4, 6])
  }

  @Test func needsADepthFrameAndASecondFrame() {
    var picker = PaymentFramePicker()
    #expect(picker.selection == nil)
    picker.offer(FrameScore(id: 1, quality: 0.9, hasDepth: false, gestureScore: 0.9))
    picker.offer(FrameScore(id: 2, quality: 0.8, hasDepth: false))
    #expect(picker.selection == nil) // no depth map at all
    picker.offer(FrameScore(id: 3, quality: 0.4, hasDepth: true))
    #expect(picker.selection == [3, 1, 2])
  }

  @Test func oneFrameIsNotEnough() {
    var picker = PaymentFramePicker()
    picker.offer(FrameScore(id: 1, quality: 0.9, hasDepth: true, gestureScore: 0.9))
    #expect(picker.selection == nil)
    picker.offer(FrameScore(id: 2, quality: 0.2, hasDepth: true))
    #expect(picker.selection == [1, 2])
  }

  @Test func theOrderFramesArriveInDoesNotMatter() {
    let frames: [FrameScore] = (1...12).map { id in
      let quality = Double(id * 37 % 11) / 11
      let gesture = Double(id * 53 % 7) / 7
      return FrameScore(id: id, quality: quality, hasDepth: id % 3 != 0, gestureScore: gesture)
    }
    var forwards = PaymentFramePicker(), backwards = PaymentFramePicker()
    frames.forEach { forwards.offer($0) }
    frames.reversed().forEach { backwards.offer($0) }
    #expect(forwards.selection == backwards.selection)
  }
}

@Suite struct HeadTurnCheckTests {
  /// Yaw of the face frame by frame; ids count from 0.
  func run(_ yaws: [Double], side: HeadTurnCheck.Side = .left, quality: Double = 0.8) -> HeadTurnCheck {
    var check = HeadTurnCheck(side: side)
    for (id, yaw) in yaws.enumerated() { check.feed(FrameScore(id: id, quality: quality, yaw: yaw)) }
    return check
  }

  @Test func keepsStraightTurnedStraight() {
    let check = run([2, 1, 8, 15, 24, 31, 44, 30, 12, 3])
    #expect(check.step == .done)
    // ids: 0 straight (first of equal quality), 4 the first turned frame within 20...35, 9 straight again.
    #expect(check.selection == [0, 4, 9])
  }

  @Test func keepsTheSharpestFrameOfEachStep() {
    var check = HeadTurnCheck(side: .left)
    check.feed(FrameScore(id: 0, quality: 0.5, yaw: 0))
    check.feed(FrameScore(id: 1, quality: 0.9, yaw: 3))
    check.feed(FrameScore(id: 2, quality: 0.4, yaw: 22))
    check.feed(FrameScore(id: 3, quality: 0.7, yaw: 30))
    check.feed(FrameScore(id: 4, quality: 0.8, yaw: 50)) // turned too far to keep
    check.feed(FrameScore(id: 5, quality: 0.6, yaw: 4))
    #expect(check.selection == [1, 3, 5])
  }

  @Test func theOtherSideDoesNotCount() {
    #expect(run([0, -15, -30, -20, 0]).step == .turn) // still asked to turn left
    #expect(run([0, -15, -30, -20, 0], side: .right).step == .done)
  }

  @Test func stepsInOrder() {
    #expect(run([30, 25]).step == .lookStraight) // never looked straight first
    #expect(run([0]).step == .turn) // looked straight: asked to turn before the head moves
    #expect(run([0, 30]).step == .lookStraightAgain)
    #expect(run([0, 30]).selection == nil)
    #expect(run([0, 50, 0]).step == .turn) // turned, but no frame worth keeping
  }

  @Test func progressFollowsTheHeadAndNeverGoesBack() {
    #expect(run([30]).progress == 0)
    #expect(run([0]).progress == 1.0 / 3)
    #expect(run([0, 10]).progress == (1 + 0.9 * 0.5) / 3) // half way to turned
    #expect(run([0, 10, 0]).progress == (1 + 0.9 * 0.5) / 3) // the head went back, the ring did not
    #expect(run([0, 30]).progress == 2.0 / 3)
    #expect(run([0, 30, 15]).progress == (2 + 0.9 * 0.5) / 3) // half way back
    #expect(run([0, 30, 3]).progress == 1)
  }

  @Test func blurryFramesAreNotKept() {
    #expect(run([0, 30, 0], quality: 0.1).step == .lookStraight)
  }

  @Test func aSecondPersonStartsItOver() {
    var check = run([0, 30])
    check.feed(FrameScore(id: 9, faceCount: 2, quality: 0.8))
    #expect(check.step == .lookStraight)
    #expect(check.progress == 0)
    #expect(check.kept.isEmpty)
  }
}

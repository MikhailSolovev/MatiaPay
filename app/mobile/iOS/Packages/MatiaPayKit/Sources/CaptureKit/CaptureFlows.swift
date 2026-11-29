import CaptureCore
import CoreGraphics
import Foundation

/// A picture ready for the wire.
public struct EncodedFrame: Sendable, Equatable {
  public let jpeg: Data
  public let depth: DepthMap?

  public init(jpeg: Data, depth: DepthMap? = nil) {
    self.jpeg = jpeg
    self.depth = depth
  }
}

/// `PaymentEvidence`: `frames[0]` carries the depth map.
public struct PaymentCapture: Sendable, Equatable {
  public let frames: [EncodedFrame]
  public let gesture: HandGesture
  public let gestureScore: Float

  public init(frames: [EncodedFrame], gesture: HandGesture, gestureScore: Float) {
    self.frames = frames
    self.gesture = gesture
    self.gestureScore = gestureScore
  }
}

public enum PaymentCaptureOutcome: Sendable, Equatable {
  case captured(PaymentCapture)
  /// The payer held a different sign: show the prompt again (research 3.4, at most 2 retries).
  case wrongGesture(HandGesture)
}

/// `SubmitIdDocumentRequest`: the zone and the picture it was read from.
public struct DocumentScan: Sendable, Equatable {
  public let mrz: MRZ
  public let image: Data

  public init(mrz: MRZ, image: Data) {
    self.mrz = mrz
    self.image = image
  }
}

/// The three captures of the app, each one loop over the frames of a `FrameSource`.
///
/// Every loop runs off the main actor (`@concurrent`: also when the caller is the main actor and whatever the
/// build's default isolation is), takes the newest frame, lets Vision look at it, and feeds the pure
/// logic of CaptureCore. Each returns nil when its task is cancelled: the caller owns the clock
/// (cancel the task when the time window is over) and starts and stops the source (`CameraScreen` does).
public enum CaptureFlows {
  public typealias Analyze = @Sendable (CameraFrame) async throws -> FrameAnalysis

  /// Screen m03: waits for the asked sign next to the one face, then returns the evidence to send.
  @concurrent public static func paymentEvidence(
    from source: any FrameSource,
    expected: HandGesture,
    analyze: Analyze = { try await VisionAnalyzer.analyze($0, hands: true) },
    onState: @Sendable (GestureGate.State) async -> Void = { _ in }
  ) async throws -> PaymentCaptureOutcome? {
    var gate = GestureGate(expected: expected)
    var picker = PaymentFramePicker()
    // At most three frames are kept alive: the camera's buffer pool is small.
    var held: [Int: CameraFrame] = [:]
    var id = 0

    for await frame in source.frames {
      let analysis = try await analyze(frame)
      let state = gate.feed(faces: analysis.faces, hands: analysis.hands, imageSize: analysis.imageSize)
      await onState(state)

      id += 1
      let face = analysis.faces.first
      picker.offer(FrameScore(
        id: id, faceCount: analysis.faces.count, quality: face?.quality ?? 0, yaw: face?.yaw ?? 0, pitch: face?.pitch ?? 0,
        // A map of another shape than the picture would be scored at the wrong place by the face service.
        hasDepth: frame.depth?.hasShape(ofImage: analysis.imageSize) == true, gestureScore: gate.lastFrameScore
      ))
      held[id] = frame
      held = held.filter { kept in picker.kept.contains { $0.id == kept.key } }

      switch state {
      case .wrongGesture(let seen):
        return .wrongGesture(seen)
      case .accepted(let score):
        // No frame with a depth map yet: keep looking, the sign is still held.
        guard let ids = picker.selection else { continue }
        let frames = encode(ids.compactMap { held[$0] }, depthOnFirst: true)
        return .captured(PaymentCapture(frames: frames, gesture: expected, gestureScore: Float(score)))
      case .waitingForFace, .waitingForGesture, .holding:
        continue
      }
    }
    return nil
  }

  /// Screen c05: the head-turn check. Returns the 2-3 JPEGs of `SubmitSelfieRequest.frames`.
  /// - Parameter onStep: after every frame: what the person is asked to do, `HeadTurnCheck.progress`, the framing.
  @concurrent public static func selfie(
    from source: any FrameSource,
    side: HeadTurnCheck.Side,
    analyze: Analyze = { try await VisionAnalyzer.analyze($0, hands: false) },
    onStep: @Sendable (HeadTurnCheck.Step, Double, FaceFraming) async -> Void = { _, _, _ in }
  ) async throws -> [Data]? {
    var check = HeadTurnCheck(side: side)
    var held: [Int: CameraFrame] = [:]
    var id = 0

    for await frame in source.frames {
      let analysis = try await analyze(frame)
      let framing = PresenceCheck.framing(faces: analysis.faces, imageSize: analysis.imageSize)
      // Too far, too close or cut off: the frame is not judged, the person is told to move.
      if framing == .good || framing == .noFace || framing == .severalFaces {
        id += 1
        let face = analysis.faces.first
        check.feed(FrameScore(id: id, faceCount: analysis.faces.count, quality: face?.quality ?? 0, yaw: face?.yaw ?? 0, pitch: face?.pitch ?? 0))
        held[id] = frame
        held = held.filter { kept in check.kept.contains { $0.id == kept.key } }
      }
      await onStep(check.step, check.progress, framing)

      if let ids = check.selection {
        return encode(ids.compactMap { held[$0] }, depthOnFirst: false).map(\.jpeg)
      }
    }
    return nil
  }

  /// Screen c03: reads the machine-readable zone and returns it with the JPEG of the very frame it was read from.
  /// - Parameter region: where the document guide is in the picture (`AspectFill.imageRegion`), nil for the whole frame.
  /// - Parameter onProgress: after every frame, how far this frame got: 0 nothing like a zone, 1/3 a zone that
  ///   does not read yet, 2/3 a zone that reads, 1 the same zone as in the frame before.
  @concurrent public static func document(
    from source: any FrameSource,
    region: CGRect? = nil,
    readText: (@Sendable (CameraFrame) async throws -> [String])? = nil,
    onProgress: @Sendable (Double) async -> Void = { _ in }
  ) async throws -> DocumentScan? {
    var stabiliser = MRZStabiliser()
    for await frame in source.frames {
      let lines = if let readText { try await readText(frame) } else { try await VisionAnalyzer.textLines(frame, region: region) }
      let read = MRZReader.read(lines)
      let mrz = stabiliser.feed(read)
      // Only a zone has "<<" in it: the filler between the names and at the end of its lines.
      await onProgress(mrz != nil ? 1 : read != nil ? 2.0 / 3 : lines.contains { $0.contains("<<") } ? 1.0 / 3 : 0)
      // The whole frame, not the region: the backend looks for the photo of the page on it.
      guard let mrz, let image = FrameEncoder.jpeg(frame, maxLongSide: 1920, quality: 0.85) else { continue }
      return DocumentScan(mrz: mrz, image: image)
    }
    return nil
  }

  /// JPEGs within the upload budget: a lower quality is tried when the usual one is too big (it never was in tests).
  static func encode(_ frames: [CameraFrame], depthOnFirst: Bool) -> [EncodedFrame] {
    var encoded: [EncodedFrame] = []
    for quality in [0.8, 0.6, 0.4] {
      encoded = frames.enumerated().compactMap { index, frame in
        FrameEncoder.jpeg(frame, quality: quality).map { EncodedFrame(jpeg: $0, depth: depthOnFirst && index == 0 ? frame.depth : nil) }
      }
      if UploadBudget.fits(jpegs: encoded.map(\.jpeg.count), depthMaps: encoded.compactMap(\.depth)) { break }
    }
    return encoded
  }
}

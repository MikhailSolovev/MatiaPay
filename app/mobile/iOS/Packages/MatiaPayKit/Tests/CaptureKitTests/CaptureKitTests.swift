import AVFoundation
import CaptureCore
import CaptureFixtures
import CaptureKit
import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import Testing

let icaoSpecimen = (
  td3: ["P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<", "L898902C36UTO7408122F1204159ZE184226B<<<<<10"],
  td1: ["I<UTOD231458907<<<<<<<<<<<<<<<", "7408122F1204159UTO<<<<<<<<<<<6", "ERIKSSON<<ANNA<MARIA<<<<<<<<<<"]
)

@Suite struct EncodingTests {
  /// Prints the JPEG sizes the spec quotes: `swift test --filter jpegSizes`.
  @Test func jpegSizes() throws {
    for (name, picture) in [("noise 1080x1440", Pictures.noise(1080, 1440)), ("scene 1080x1440", Pictures.scene(1080, 1440)), ("document 1080x1920", Pictures.document(mrz: icaoSpecimen.td3))] {
      let frame = CameraFrame(image: try PixelBuffers.make(from: picture), time: 0)
      let face = try #require(FrameEncoder.jpeg(frame))
      let page = try #require(FrameEncoder.jpeg(frame, maxLongSide: 1920, quality: 0.85))
      print("JPEG \(name): quality 0.8, long side 1440 -> \(face.count) bytes; quality 0.85, long side 1920 -> \(page.count) bytes")
    }
  }

  @Test func scalesDownAndStaysInsideTheBudgetEvenForNoise() throws {
    let frame = CameraFrame(image: try PixelBuffers.make(from: Pictures.noise(3024, 4032)), time: 0)
    let jpeg = try #require(FrameEncoder.jpeg(frame))
    #expect(Pictures.size(ofJPEG: jpeg) == CGSize(width: 1080, height: 1440))
    // Three frames of pure noise and a depth map: still inside the app's 4 MiB, half of what the backend takes.
    #expect(UploadBudget.fits(jpegs: [jpeg.count, jpeg.count, jpeg.count], depthMaps: [.syntheticFace()]))
    // Upright pixels, no EXIF orientation for a decoder to apply.
    let properties = CGImageSourceCopyPropertiesAtIndex(CGImageSourceCreateWithData(jpeg as CFData, nil)!, 0, nil) as? [CFString: Any]
    #expect((properties?[kCGImagePropertyOrientation] as? Int ?? 1) == 1)
  }
}

@Suite struct DepthConversionTests {
  /// An AVDepthData as the TrueDepth camera delivers it, built from raw values.
  func depthData(_ values: [Float], width: Int, height: Int, type: OSType) throws -> AVDepthData {
    var data = Data()
    for value in values { withUnsafeBytes(of: Float16(value).bitPattern) { data.append(contentsOf: $0) } }
    return try AVDepthData(fromDictionaryRepresentation: [
      kCGImageAuxiliaryDataInfoData: data,
      kCGImageAuxiliaryDataInfoDataDescription: [
        kCGImagePropertyPixelFormat: type, kCGImagePropertyWidth: width, kCGImagePropertyHeight: height, kCGImagePropertyBytesPerRow: width * 2,
      ],
    ])
  }

  @Test func depthInMetresIsCopiedRowByRow() throws {
    let source = try depthData([0.5, 1, .nan, 0.25, 0.3, 0.75], width: 3, height: 2, type: kCVPixelFormatType_DepthFloat16)
    let map = try #require(DepthConversion.depthMap(from: source))
    #expect(map.width == 3 && map.height == 2)
    let metres = map.metres
    #expect(metres[0] == 0.5 && metres[1] == 1 && metres[2].isNaN && metres[3] == 0.25 && metres[5] == 0.75)
  }

  @Test func disparityIsConvertedToMetres() throws {
    // Disparity is 1 / metres: 2 -> 0.5 m, 4 -> 0.25 m. A hole stays a hole.
    let source = try depthData([2, 4, .nan, 1], width: 2, height: 2, type: kCVPixelFormatType_DisparityFloat16)
    let metres = try #require(DepthConversion.depthMap(from: source)).metres
    #expect(metres[0] == 0.5 && metres[1] == 0.25 && metres[3] == 1)
    #expect(!(metres[2].isFinite && metres[2] > 0))
  }
}

// A flow that never ends is a bug: fail after a minute instead of hanging.
@Suite(.timeLimit(.minutes(1))) struct ReplayAndFlowTests {
  let picture = Pictures.scene(1080, 1440)
  /// A face 300 px wide in the middle, and the payer's hand next to it showing `gesture`.
  func analysis(_ gesture: HandGesture?, faces: Int = 1, quality: Double = 0.8, yaw: Double = 0) -> FrameAnalysis {
    var hand: SyntheticHand? = gesture.map(SyntheticHand.init)
    hand?.scale = 20
    hand?.offset = CGPoint(x: 850, y: 500)
    let face = FaceReading(box: CGRect(x: 390, y: 700, width: 300, height: 300), yaw: yaw, quality: quality)
    return FrameAnalysis(imageSize: CGSize(width: 1080, height: 1440), faces: Array(repeating: face, count: faces), hands: hand.map { [$0.pose] } ?? [])
  }

  /// Answers the analysis of the n-th frame from a script, then keeps repeating the last one.
  final class Script: Sendable {
    let steps: [FrameAnalysis]
    let count = Mutex(0)
    init(_ steps: [FrameAnalysis]) { self.steps = steps }
    func next() -> FrameAnalysis {
      count.withLock { n in
        defer { n += 1 }
        return steps[min(n, steps.count - 1)]
      }
    }
  }

  @Test func replaysFramesAndStops() async throws {
    let source = try ReplayFrameSource(pictures: [(picture, .syntheticFace())], framesPerSecond: 60)
    #expect(await source.requestAccess())
    await source.start()
    var seen = 0
    for await frame in source.frames {
      #expect(frame.size == CGSize(width: 1080, height: 1440))
      #expect(frame.depth?.hasShape(ofImage: frame.size) == true)
      seen += 1
      if seen == 3 { break }
    }
    await source.stop()
    #expect(seen == 3)
    #expect(try await ReplayFrameSource(pictures: [(picture, nil)], accessGranted: false).requestAccess() == false)
  }

  @Test func paymentEvidenceOnceTheSignIsHeld() async throws {
    let source = try ReplayFrameSource(pictures: [(picture, .syntheticFace())], framesPerSecond: 120)
    await source.start()
    // Nobody, then the payer without a sign, then the sign held.
    let script = Script([analysis(nil, faces: 0), analysis(nil), analysis(nil), analysis(.victory)])
    let states = Mutex<[GestureGate.State]>([])

    let outcome = try await CaptureFlows.paymentEvidence(
      from: source, expected: .victory, analyze: { _ in script.next() }, onState: { state in states.withLock { $0.append(state) } }
    )
    await source.stop()

    guard case .captured(let capture) = outcome else {
      Issue.record("\(String(describing: outcome))")
      return
    }
    #expect(capture.gesture == .victory)
    #expect((0.5...1).contains(capture.gestureScore))
    // 2-3 JPEGs; the first one, and only it, carries the depth map, of the picture's shape.
    #expect((2...3).contains(capture.frames.count))
    #expect(capture.frames[0].depth == .syntheticFace())
    #expect(capture.frames.dropFirst().allSatisfy { $0.depth == nil })
    #expect(capture.frames.allSatisfy { Pictures.size(ofJPEG: $0.jpeg) == CGSize(width: 1080, height: 1440) })
    #expect(UploadBudget.fits(jpegs: capture.frames.map(\.jpeg.count), depthMaps: capture.frames.compactMap(\.depth)))
    #expect(states.withLock { $0 }.prefix(3) == [.waitingForFace(.noFace), .waitingForGesture, .waitingForGesture])
    #expect(states.withLock { $0 }.last.map { if case .accepted = $0 { true } else { false } } == true)
  }

  @Test func aWrongSignEndsTheCapture() async throws {
    let source = try ReplayFrameSource(pictures: [(picture, .syntheticFace())], framesPerSecond: 120)
    await source.start()
    let script = Script([analysis(.openPalm)])
    let outcome = try await CaptureFlows.paymentEvidence(from: source, expected: .victory, analyze: { _ in script.next() })
    await source.stop()
    #expect(outcome == .wrongGesture(.openPalm))
  }

  @Test func cancellingEndsTheCaptureWithNothing() async throws {
    let source = try ReplayFrameSource(pictures: [(picture, .syntheticFace())], framesPerSecond: 120)
    await source.start()
    let script = Script([analysis(nil)])
    let capture = Task { try await CaptureFlows.paymentEvidence(from: source, expected: .victory, analyze: { _ in script.next() }) }
    try await Task.sleep(for: .milliseconds(100))
    capture.cancel() // what the screen does when the time window is over
    #expect(try await capture.value == nil)
    await source.stop()
  }

  @Test func selfieAfterTheHeadTurn() async throws {
    let source = try ReplayFrameSource(pictures: [(picture, nil)], framesPerSecond: 120)
    await source.start()
    let script = Script([0, 4, 15, 26, 30, 12, 2].map { analysis(nil, yaw: $0) })
    let moves = Mutex<[(step: HeadTurnCheck.Step, progress: Double)]>([])
    let frames = try #require(try await CaptureFlows.selfie(
      from: source, side: .left, analyze: { _ in script.next() }, onStep: { step, progress, _ in moves.withLock { $0.append((step, progress)) } }
    ))
    await source.stop()
    #expect(frames.count == 3)
    #expect(frames.allSatisfy { Pictures.size(ofJPEG: $0) == CGSize(width: 1080, height: 1440) })
    #expect(UploadBudget.fits(jpegs: frames.map(\.count)))
    // The screen is told what to ask for after every frame, and its ring only grows.
    let seen = moves.withLock { $0 }
    #expect(seen.map(\.step) == [.turn, .turn, .turn, .lookStraightAgain, .lookStraightAgain, .lookStraightAgain, .done])
    #expect(seen.map(\.progress) == seen.map(\.progress).sorted())
    #expect(seen.first?.progress == 1.0 / 3 && seen.last?.progress == 1)
  }

  @Test func documentScanTellsHowFarEachFrameGot() async throws {
    let source = try ReplayFrameSource(pictures: [(picture, nil)], framesPerSecond: 120)
    await source.start()
    // An empty table, a zone too blurred to read, the zone, the same zone again.
    let frames = Mutex([[], ["P<UTOERIKSSON<<ANNA", "L898902C36UTO"], icaoSpecimen.td3, icaoSpecimen.td3].makeIterator())
    let progress = Mutex<[Double]>([])
    let scan = try await CaptureFlows.document(
      from: source, readText: { _ in frames.withLock { $0.next() ?? [] } }, onProgress: { value in progress.withLock { $0.append(value) } }
    )
    await source.stop()
    #expect(scan?.mrz.lines == icaoSpecimen.td3)
    #expect(progress.withLock { $0 } == [0, 1.0 / 3, 2.0 / 3, 1])
  }
}

/// These run Apple Vision itself, on the Mac: the same framework generation the iPhone has, not the same camera.
@Suite(.timeLimit(.minutes(2))) struct VisionTests {
  @Test(arguments: ["Courier New", "Menlo"]) func readsAPassportZoneFromAPicture(_ font: String) async throws {
    let frame = CameraFrame(image: try PixelBuffers.make(from: Pictures.document(mrz: icaoSpecimen.td3, font: font)), time: 0)
    let lines = try await VisionAnalyzer.textLines(frame)
    print("OCR \(font):", lines)
    #expect(MRZReader.read(lines)?.lines == icaoSpecimen.td3)
  }

  @Test func readsAnIdentityCardZoneInsideTheGuideRegion() async throws {
    let frame = CameraFrame(image: try PixelBuffers.make(from: Pictures.document(mrz: icaoSpecimen.td1)), time: 0)
    // The page lies between 15% and 55% of the height from the top; the region is given with the origin top-left.
    let lines = try await VisionAnalyzer.textLines(frame, region: CGRect(x: 0, y: 0.15, width: 1, height: 0.45))
    print("OCR TD1 in region:", lines)
    #expect(MRZReader.read(lines)?.lines == icaoSpecimen.td1)
    // Looking only at the top of the picture finds no zone: the region is honoured.
    #expect(MRZReader.read(try await VisionAnalyzer.textLines(frame, region: CGRect(x: 0, y: 0, width: 1, height: 0.1))) == nil)
  }

  @Test func documentScanReturnsTheZoneAndThePictureItWasReadFrom() async throws {
    let source = try ReplayFrameSource(pictures: [(Pictures.document(mrz: icaoSpecimen.td3), nil)], framesPerSecond: 30)
    await source.start()
    let scan = try #require(try await CaptureFlows.document(from: source))
    await source.stop()
    #expect(scan.mrz.wireString == icaoSpecimen.td3.joined(separator: "\n"))
    #expect(scan.mrz.isExpired(today: "261128")) // the specimen ran out in 2012: the screen must say so
    #expect(Pictures.size(ofJPEG: scan.image) == CGSize(width: 1080, height: 1920))
    print("document JPEG:", scan.image.count, "bytes")
  }

  /// Needs a photo: FACE_SAMPLE=/path/to/group.jpg (insightface's t1.jpg has six people).
  @Test func findsFacesWithPoseAndQuality() async throws {
    guard let path = ProcessInfo.processInfo.environment["FACE_SAMPLE"], let picture = Pictures.load(path) else { return }
    let frame = CameraFrame(image: try PixelBuffers.make(from: picture), time: 0)
    let analysis = try await VisionAnalyzer.analyze(frame, hands: true)
    print("FACES in \(Int(analysis.imageSize.width))x\(Int(analysis.imageSize.height)):")
    for face in analysis.faces.sorted(by: { $0.box.minX < $1.box.minX }) {
      print(String(format: "  box x %.0f y %.0f w %.0f h %.0f  yaw %.1f pitch %.1f roll %.1f  quality %.2f", face.box.minX, face.box.minY, face.box.width, face.box.height, face.yaw, face.pitch, face.roll, face.quality))
    }
    let jpeg = try #require(FrameEncoder.jpeg(frame))
    print(String(format: "JPEG of this photo at quality 0.8: %d bytes, %.3f bytes per pixel", jpeg.count, Double(jpeg.count) / Double(picture.width * picture.height)))
    print("HANDS:", analysis.hands.map { "joints \($0.joints.count) confidence \($0.confidence) -> \(String(describing: GestureClassifier.classify($0)))" })
    #expect(analysis.faces.count == Int(ProcessInfo.processInfo.environment["FACE_SAMPLE_COUNT"] ?? "6"))
    #expect(analysis.faces.allSatisfy { $0.quality > 0 && CGRect(origin: .zero, size: analysis.imageSize).contains($0.box) })
    #expect(PresenceCheck.framing(faces: analysis.faces, imageSize: analysis.imageSize) == .severalFaces)
  }
}

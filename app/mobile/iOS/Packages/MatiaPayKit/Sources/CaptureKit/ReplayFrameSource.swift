import CaptureCore
import CoreGraphics
import CoreVideo
import Foundation

/// The fake camera: replays pictures in a loop. For the simulator, SwiftUI previews and tests.
public actor ReplayFrameSource: FrameSource {
  public nonisolated let preview: CameraPreviewSource
  public nonisolated let frames: AsyncStream<CameraFrame>
  private let continuation: AsyncStream<CameraFrame>.Continuation
  private let pictures: [(image: CVReadOnlyPixelBuffer, depth: DepthMap?)]
  private let framesPerSecond: Double
  private let accessGranted: Bool
  private var playing: Task<Void, Never>?

  /// - Parameters:
  ///   - pictures: upright pictures, replayed in order, each with the depth map to deliver with it.
  ///   - accessGranted: false plays the "camera access denied" state.
  public init(pictures: [(image: CGImage, depth: DepthMap?)], framesPerSecond: Double = 15, accessGranted: Bool = true) throws {
    precondition(!pictures.isEmpty)
    self.pictures = try pictures.map { (try PixelBuffers.make(from: $0.image), $0.depth) }
    self.framesPerSecond = framesPerSecond
    self.accessGranted = accessGranted
    preview = .still(pictures[0].image)
    (frames, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
  }

  public func requestAccess() -> Bool { accessGranted }

  public func start() {
    guard playing == nil else { return }
    let (pictures, continuation, interval) = (pictures, continuation, 1 / framesPerSecond)
    playing = Task {
      var count = 0
      while !Task.isCancelled {
        let picture = pictures[count % pictures.count]
        continuation.yield(CameraFrame(image: picture.image, depth: picture.depth, time: Double(count) * interval))
        count += 1
        try? await Task.sleep(for: .seconds(interval))
      }
    }
  }

  public func stop() {
    playing?.cancel()
    playing = nil
  }
}

public enum PixelBuffers {
  /// A BGRA pixel buffer holding the picture.
  public static func make(from image: CGImage) throws -> CVReadOnlyPixelBuffer {
    var buffer: CVPixelBuffer?
    let attributes = [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
    CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, attributes, &buffer)
    guard let buffer else { throw CameraError.unsupported("pixel buffer \(image.width) x \(image.height)") }

    CVPixelBufferLockBaseAddress(buffer, [])
    let context = CGContext(
      data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height, bitsPerComponent: 8,
      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    )
    context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    CVPixelBufferUnlockBaseAddress(buffer, [])
    // Last use of `buffer` here: the wrapper takes it over ("sending").
    return CVReadOnlyPixelBuffer(unsafeBuffer: buffer)
  }
}

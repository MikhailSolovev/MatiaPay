import AVFoundation
import CaptureCore
import CoreGraphics
import CoreVideo
import Foundation

/// One camera frame, ready to cross between tasks.
///
/// The picture is UPRIGHT and NOT mirrored: pixel (0, 0) is the top-left corner of the scene as the camera
/// sees it. The depth map, when there is one, is upright the same way and covers the same view.
public struct CameraFrame: Sendable {
  /// `CVPixelBuffer` is not Sendable; `CVReadOnlyPixelBuffer` (iOS 26) is its Sendable, read-only wrapper.
  public let image: CVReadOnlyPixelBuffer
  public let depth: DepthMap?
  /// Seconds on the capture clock; only differences mean anything.
  public let time: TimeInterval

  public init(image: CVReadOnlyPixelBuffer, depth: DepthMap? = nil, time: TimeInterval) {
    self.image = image
    self.depth = depth
    self.time = time
  }

  public var size: CGSize {
    image.withUnsafeBuffer { CGSize(width: CVPixelBufferGetWidth($0), height: CVPixelBufferGetHeight($0)) }
  }
}

/// What the screen shows behind its overlay.
public enum CameraPreviewSource: @unchecked Sendable {
  /// The live camera. `AVCaptureSession` is not marked Sendable, but handing it to a preview layer on the
  /// main thread while another queue runs it is what it is built for.
  case session(AVCaptureSession)
  /// A still picture: the fake source in the simulator, in previews and in UI tests.
  case still(CGImage)
}

/// Where camera frames come from. The app talks to this, never to AVFoundation: on a phone it is
/// `LiveCamera`, in the simulator (which has no camera) and in tests it is `ReplayFrameSource`.
public protocol FrameSource: Sendable {
  var preview: CameraPreviewSource { get }
  /// The newest frame only: a reader slower than the camera skips frames, it never queues them.
  /// One reader at a time. Stays open across `stop()` and `start()`.
  var frames: AsyncStream<CameraFrame> { get }
  /// Asks for the camera the first time; false when the person said no (now or earlier).
  func requestAccess() async -> Bool
  func start() async throws
  func stop() async
}

public enum CameraError: Error, Equatable {
  /// This iPhone has no camera of the kind the screen needs (payments need the TrueDepth camera).
  case noCamera
  /// The camera offers no format, depth map or rotation the capture needs.
  case unsupported(String)
}

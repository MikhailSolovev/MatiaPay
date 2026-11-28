#if os(iOS)
import AVFoundation
import CaptureCore
import os

/// The real camera. An actor whose executor IS the capture queue: every touch of the session, the device
/// and the outputs (none of them Sendable) happens on that one serial queue, and the delegate callbacks
/// arrive on it too. `startRunning()` blocks for a moment; here it blocks the capture queue, never the main thread.
public actor LiveCamera: FrameSource {
  public enum Kind: Sendable {
    /// Front TrueDepth camera, a depth map with every frame: payments (screen m03).
    case faceWithDepth
    /// Front camera without depth, also on iPhones that have no TrueDepth camera: the enrolment selfie (c05).
    case face
    /// Back camera, 1920 x 1080: the ID document (c03).
    case document
  }

  /// Rotation that makes camera buffers upright while the phone is held upright.
  // shortcut: fixed for a portrait-only iPhone app. For iPad or landscape read it from
  // AVCaptureDevice.RotationCoordinator (front cameras of 2024+ iPads sit on the long edge).
  static let portraitAngle: CGFloat = 90

  private let queue = DispatchSerialQueue(label: "com.matiapay.camera")
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  public nonisolated let preview: CameraPreviewSource
  public nonisolated let frames: AsyncStream<CameraFrame>
  private let kind: Kind
  private let session: AVCaptureSession
  private let relay: FrameRelay
  private var synchronizer: AVCaptureDataOutputSynchronizer?
  private var configured = false

  public init(_ kind: Kind) {
    self.kind = kind
    let session = AVCaptureSession()
    self.session = session
    preview = .session(session)
    let (frames, continuation) = AsyncStream.makeStream(of: CameraFrame.self, bufferingPolicy: .bufferingNewest(1))
    self.frames = frames
    relay = FrameRelay(continuation)
  }

  /// Shows the system prompt the first time. Info.plist must have NSCameraUsageDescription, or the app is killed here.
  public nonisolated func requestAccess() async -> Bool {
    await AVCaptureDevice.requestAccess(for: .video)
  }

  public func start() throws {
    if !configured {
      try configure()
      configured = true
    }
    if !session.isRunning { session.startRunning() }
  }

  public func stop() {
    if session.isRunning { session.stopRunning() }
  }

  private func configure() throws {
    session.beginConfiguration()
    defer { session.commitConfiguration() }

    let device = switch kind {
    case .faceWithDepth: AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front)
    case .face: AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front)
      ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
    case .document: AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }
    guard let device else { throw CameraError.noCamera }

    let input = try AVCaptureDeviceInput(device: device)
    let video = AVCaptureVideoDataOutput()
    video.alwaysDiscardsLateVideoFrames = true
    guard session.canAddInput(input), session.canAddOutput(video) else { throw CameraError.unsupported("video output") }
    session.addInput(input)
    session.addOutput(video)

    try device.lockForConfiguration()
    defer { device.unlockForConfiguration() }

    var depth: AVCaptureDepthDataOutput?
    if kind == .document {
      session.sessionPreset = .hd1920x1080
      // A document is held 15-25 cm from the lens.
      if device.isAutoFocusRangeRestrictionSupported { device.autoFocusRangeRestriction = .near }
    } else {
      let infos = device.formats.map { format in
        let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        return CameraFormatInfo(
          width: Int(size.width), height: Int(size.height), hasDepth: !format.supportedDepthDataFormats.isEmpty,
          maxFrameRate: format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
        )
      }
      guard let index = CameraFormatPicker.faceFormat(infos, needsDepth: kind == .faceWithDepth) else {
        throw CameraError.unsupported("no 4:3 format")
      }
      // Setting a format switches the session to the input's own settings (preset .inputPriority).
      device.activeFormat = device.formats[index]
    }

    if kind == .faceWithDepth {
      let output = AVCaptureDepthDataOutput()
      // Raw measurements: filtering smooths over time and fills holes with made-up values, and the
      // backend's depth check should see what the sensor saw. Holes arrive as NaN, which it skips.
      output.isFilteringEnabled = false
      output.alwaysDiscardsLateDepthData = true
      guard session.canAddOutput(output) else { throw CameraError.unsupported("depth output") }
      session.addOutput(output)

      // Depth in metres as float16 if the camera has it (else disparity arrives and DepthConversion converts), the largest map.
      let formats = device.activeFormat.supportedDepthDataFormats
      let metres = formats.filter { CMFormatDescriptionGetMediaSubType($0.formatDescription) == kCVPixelFormatType_DepthFloat16 }
      device.activeDepthDataFormat = (metres.isEmpty ? formats : metres).max {
        CMVideoFormatDescriptionGetDimensions($0.formatDescription).width < CMVideoFormatDescriptionGetDimensions($1.formatDescription).width
      }

      // One callback with the video frame and the depth map of the same instant.
      let synchronizer = AVCaptureDataOutputSynchronizer(dataOutputs: [video, output])
      synchronizer.setDelegate(relay, queue: queue)
      self.synchronizer = synchronizer
      depth = output
    } else {
      video.setSampleBufferDelegate(relay, queue: queue)
    }

    // Upright and not mirrored, video and depth alike: both outputs rotate their buffers physically,
    // so the JPEG and the depth map lie over each other without any maths of ours.
    for connection in [video.connection(with: .video), depth?.connection(with: .depthData)].compactMap(\.self) {
      guard connection.isVideoRotationAngleSupported(Self.portraitAngle) else { throw CameraError.unsupported("rotation") }
      connection.videoRotationAngle = Self.portraitAngle
      if connection.isVideoMirroringSupported {
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = false
      }
    }
  }
}

/// Receives the capture callbacks on the camera queue and turns them into Sendable frames.
private final class FrameRelay: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureDataOutputSynchronizerDelegate {
  private let continuation: AsyncStream<CameraFrame>.Continuation
  private let log = Logger(subsystem: "com.matiapay.capture", category: "camera")

  init(_ continuation: AsyncStream<CameraFrame>.Continuation) {
    self.continuation = continuation
  }

  // Video alone (selfie, document).
  func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
    emit(sampleBuffer, depth: nil)
  }

  // Video with depth (payments). A frame whose depth map was dropped still goes out, without one.
  func dataOutputSynchronizer(_ synchronizer: AVCaptureDataOutputSynchronizer, didOutput collection: AVCaptureSynchronizedDataCollection) {
    guard let video = collection.synchronizedData(for: synchronizer.dataOutputs[0]) as? AVCaptureSynchronizedSampleBufferData else { return }
    guard !video.sampleBufferWasDropped else {
      // Out of buffers means somebody holds on to too many frames: see PaymentFramePicker.
      if video.droppedReason == .outOfBuffers { log.error("camera frame dropped: out of buffers") }
      return
    }
    let depth = collection.synchronizedData(for: synchronizer.dataOutputs[1]) as? AVCaptureSynchronizedDepthData
    emit(video.sampleBuffer, depth: depth.flatMap { $0.depthDataWasDropped ? nil : DepthConversion.depthMap(from: $0.depthData) })
  }

  private func emit(_ sampleBuffer: CMSampleBuffer, depth: DepthMap?) {
    guard let pixelBuffer = sampleBuffer.imageBuffer else { return }
    // `CVReadOnlyPixelBuffer(unsafeBuffer:)` takes its buffer as `sending`, and the compiler cannot prove that
    // a buffer handed to a delegate method is used by nobody else. AVFoundation promises it: the frame is ours
    // to read, and nobody writes to it, for as long as we keep it. The box states that promise for this one value.
    let ours = Promised(value: pixelBuffer)
    continuation.yield(CameraFrame(
      image: CVReadOnlyPixelBuffer(unsafeBuffer: ours.value), depth: depth, time: sampleBuffer.presentationTimeStamp.seconds
    ))
  }

  private struct Promised: @unchecked Sendable {
    let value: CVPixelBuffer
  }
}
#endif

import AVFoundation
import SwiftUI

/// The camera picture behind a screen: the live preview layer, or the fake source's still picture.
public struct CameraPreview: View {
  let source: CameraPreviewSource

  public init(_ source: CameraPreviewSource) {
    self.source = source
  }

  public var body: some View {
    switch source {
    case .still(let image):
      // An overlay, so the picture fills the space it is given without growing it: a filled image is
      // wider than the screen and would push everything laid out over it past the edges.
      Color.clear.overlay { Image(decorative: image, scale: 1).resizable().scaledToFill() }.clipped()
    case .session(let session):
      #if os(iOS)
      SessionPreview(session: session)
      #else
      Color.black
      #endif
    }
  }
}

#if os(iOS)
/// `AVCaptureVideoPreviewLayer` as the backing layer of a UIView, so it resizes with the view.
/// For the front camera the layer mirrors the picture itself, like a mirror; the frames we send are not mirrored.
private struct SessionPreview: UIViewRepresentable {
  let session: AVCaptureSession

  func makeUIView(context: Context) -> PreviewView {
    let view = PreviewView()
    view.previewLayer.session = session
    view.previewLayer.videoGravity = .resizeAspectFill
    return view
  }

  func updateUIView(_ view: PreviewView, context: Context) {}

  final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
  }
}

/// A screen with the camera behind `content`. Owns the permission flow and the camera's life:
/// it runs while the screen is on and the app is active, and stops otherwise.
public struct CameraScreen<Content: View>: View {
  enum Access { case asking, granted, denied }

  private let source: any FrameSource
  private let content: Content
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL
  @State private var access = Access.asking
  @State private var failure: String?

  public init(source: any FrameSource, @ViewBuilder content: () -> Content) {
    self.source = source
    self.content = content()
  }

  public var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()
      switch access {
      case .asking:
        EmptyView()
      case .granted:
        CameraPreview(source.preview).ignoresSafeArea()
        content
        if let failure { Text(failure).foregroundStyle(.white) }
      case .denied:
        // Placeholder for the designed state. iOS never asks twice: only Settings can turn the camera back on,
        // and iOS restarts the app when the switch there is flipped.
        VStack(spacing: 16) {
          Text("MatiaPay needs the camera").foregroundStyle(.white)
          Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
        }
      }
    }
    // Runs again on every change of the scene phase; the task of the phase before is cancelled first.
    .task(id: scenePhase) {
      guard scenePhase == .active else {
        await source.stop()
        return
      }
      guard await source.requestAccess() else {
        access = .denied
        return
      }
      access = .granted
      do {
        try await source.start()
        failure = nil
      } catch {
        failure = String(describing: error)
      }
    }
    .onDisappear {
      Task { await source.stop() }
    }
  }
}
#endif

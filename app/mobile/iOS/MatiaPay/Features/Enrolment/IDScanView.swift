import CaptureCore
import CaptureKit
import SwiftUI

/// c03 ID scan: the back camera reads the machine-readable zone of a passport or an ID card.
/// There is no button to press: the zone is sent as soon as it is read.
struct IDScanView: View {
    let model: EnrolmentModel
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var source: (any FrameSource)?
    /// The guide frame and the whole preview, both in global coordinates.
    @State private var guide = CGRect.zero
    @State private var screen = CGRect.zero
    @State private var isSlow = false

    private struct Round: Equatable {
        var number: Int
        var guide: CGRect
    }

    private var status: String {
        if model.isBusy { return "Checking…" }
        if model.captureProgress > 0 { return "Hold still…" }
        return isSlow ? "Move closer and avoid glare" : "Fit the page in the frame"
    }

    /// How much of the guide is coloured: follows the reading of the zone, all of it while the page is checked.
    private var progress: Double { model.isBusy ? 1 : model.captureProgress }

    var body: some View {
        ZStack {
            if let source {
                CameraScreen(source: source) { overlay }
            }
        }
        .screenBackground(.cameraBackground)
        .locksModeSwitch()
        // Starts when the guide is laid out, and again after "Cancel" on a failed upload.
        .task(id: Round(number: model.captureRound, guide: guide)) {
            let source = source ?? app.dependencies.capture.source(.document)
            self.source = source
            // The overlay, and so the guide, shows up once the camera is allowed. Until then
            // only the permission is asked: a refusal leads to the designed "Allow camera access".
            guard !guide.isEmpty else {
                await model.checkCameraAccess(source)
                return
            }
            await model.scanDocument(from: source, region: region)
        }
        .task(id: model.captureRound) {
            isSlow = false
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { isSlow = true }
        }
        .onChange(of: status) { enrolmentAnnounce(status) }
        // A VoiceOver user cannot see that the page was in the frame.
        .sensoryFeedback(.success, trigger: model.isBusy) { _, isBusy in isBusy }
    }

    /// Where the guide is in the camera picture, so only the text inside it is read.
    private var region: CGRect? {
        guard !screen.isEmpty else { return nil }
        // shortcut: only the 9:16 shape of the picture matters here and both cameras of this screen
        // have it (LiveCamera's 1920 x 1080 preset, the demo still); pass the frame size when that changes.
        return AspectFill.imageRegion(
            for: guide.offsetBy(dx: -screen.minX, dy: -screen.minY),
            viewSize: screen.size,
            imageSize: CGSize(width: 9, height: 16)
        )
    }

    private var overlay: some View {
        ZStack {
            EnrolmentCameraDimmer(opening: guide, cornerRadius: 20)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { screen = $0 }
            VStack(spacing: 0) {
                HStack {
                    Button("Close", systemImage: "xmark") { model.close() }
                        .buttonStyle(.glassCircle(.dark))
                        .accessibilityIdentifier("c03.close")
                    Spacer()
                    GlassPill("Scan your ID", glass: .dark)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("c03.title")
                    Spacer()
                    // Keeps the title in the middle.
                    Color.clear.frame(width: 46, height: 46)
                }
                .padding(.horizontal, AppLayout.navInset)
                Text("Scan the photo page of your passport or ID card")
                    .appText(.title3, .white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppLayout.cameraMargin)
                    .padding(.top, 35)
                    .accessibilityIdentifier("c03.headline")
                HStack(spacing: 6) {
                    Image.sun.iconBox(20).accessibilityHidden(true)
                    Text("Good light, no glare")
                        .appText(.subhead)
                        .accessibilityIdentifier("c03.hint")
                }
                .foregroundStyle(Color.onDarkSecondary)
                .padding(.top, 8)
                // The shape of an ID-1 card; a passport page fits by its width.
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.95), lineWidth: 2)
                    .overlay {
                        // 4 pt on the inner edge of the guide, over the white line.
                        GuideOutline(cornerRadius: 18)
                            .trim(from: 0, to: progress)
                            .stroke(Color.accentButton, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .padding(2)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: progress)
                    }
                    .aspectRatio(341.0 / 215.0, contentMode: .fit)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { guide = $0 }
                    .padding(.horizontal, 26)
                    .padding(.top, 44)
                    // Its full size first; the space under it takes what is left.
                    .layoutPriority(1)
                    .accessibilityHidden(true)
                GlassPill(glass: .dark) {
                    if model.isBusy {
                        Spinner(size: 18, lineWidth: 2.5, tint: .white, track: .ringTrackOnDark)
                    }
                    Text(status)
                        .appText(.pillValue)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("c03.status")
                }
                .padding(.horizontal, AppLayout.cameraMargin)
                .padding(.top, 23)
                Spacer(minLength: 0)
                // "Enter details manually" of the mock is left out until product decides whether typed
                // document data may open an account (enrolment spec, open question 2).
            }
            // Larger text would push the guide off the screen.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
    }
}

/// The outline of the guide from the middle of its top edge, clockwise, so that `trim` grows from there.
private struct GuideOutline: Shape {
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            let corners = [(rect.maxX, rect.minY), (rect.maxX, rect.maxY), (rect.minX, rect.maxY), (rect.minX, rect.minY), (rect.maxX, rect.minY)]
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            for (corner, next) in zip(corners, corners.dropFirst()) {
                path.addArc(tangent1End: CGPoint(x: corner.0, y: corner.1), tangent2End: CGPoint(x: next.0, y: next.1), radius: cornerRadius)
            }
            path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        }
    }
}

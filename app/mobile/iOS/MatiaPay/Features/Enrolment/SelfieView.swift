import CaptureCore
import CaptureKit
import SwiftUI

/// c05 Selfie: the head-turn check on the front camera. Three steps (straight, turned, straight
/// again), then the frames are sent; nothing to press.
struct SelfieView: View {
    let model: EnrolmentModel
    @Environment(AppEnvironment.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var source: (any FrameSource)?
    /// The progress ticks in global coordinates.
    @State private var oval = CGRect.zero

    /// 0, 1 or 2 while the check runs; 3 when it is done.
    private var stepNumber: Int {
        if model.isBusy { return 3 }
        return switch model.selfieStep {
        case .lookStraight: 0
        case .turn: 1
        case .lookStraightAgain: 2
        case .done: 3
        }
    }

    private var prompt: String {
        if stepNumber == 3 { return "Checking…" }
        switch model.faceFraming {
        case .good: break
        case .severalFaces: return "Only you in the picture, please"
        default: return "Fit your face in the oval"
        }
        return model.selfieStep == .turn ? "Slowly turn your head to the left" : "Look straight at the camera"
    }

    private var showsArrow: Bool { stepNumber == 1 && model.faceFraming == .good }

    /// Follows the head; full while the selfie is checked.
    private var progress: Double { stepNumber == 3 ? 1 : model.captureProgress }

    var body: some View {
        ZStack {
            if let source {
                CameraScreen(source: source) { overlay }
            }
        }
        .screenBackground(.cameraBackground)
        .locksModeSwitch()
        // Runs again after "Cancel" on a failed upload.
        .task(id: model.captureRound) {
            let source = source ?? app.dependencies.capture.source(.face)
            self.source = source
            await model.takeSelfie(from: source)
        }
        // The ticks and the dash are only visible: say and tap each step.
        .onChange(of: prompt) { enrolmentAnnounce(prompt) }
        .sensoryFeedback(.impact(weight: .light), trigger: stepNumber)
    }

    private var overlay: some View {
        ZStack {
            // The face shows inside the ticks.
            EnrolmentCameraDimmer(opening: oval.insetBy(dx: ProgressTicks.depth, dy: ProgressTicks.depth))
            VStack(spacing: 0) {
                HStack {
                    Button("Close", systemImage: "xmark") { model.close() }
                        .buttonStyle(.glassCircle(.dark))
                        .accessibilityIdentifier("c05.close")
                    Spacer()
                }
                .padding(.horizontal, AppLayout.navInset)
                GlassPill(glass: .dark, height: 46) {
                    if stepNumber == 3 {
                        Spinner(size: 20, lineWidth: 2.5, tint: .white, track: .ringTrackOnDark)
                    } else if showsArrow {
                        // Poppins has no arrow glyph.
                        Image.arrowLeft.iconBox(20).accessibilityHidden(true)
                    }
                    Text(prompt)
                        .appText(.headline)
                        .multilineTextAlignment(.center)
                        .accessibilityValue(stepNumber < 3 ? "Step \(stepNumber + 1) of 3" : "")
                        .accessibilityIdentifier("c05.step")
                }
                .padding(.horizontal, AppLayout.cameraMargin)
                .padding(.top, 15)
                // The 276 x 356 opening of the design and the ticks round it.
                ProgressTicks(progress: progress)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: progress)
                    .aspectRatio(317.0 / 397.0, contentMode: .fit)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { oval = $0 }
                    .frame(maxWidth: 317, maxHeight: 397)
                    .padding(.top, 22)
                    // Its full size first (smaller only on a short screen); the space under it takes what is left.
                    .layoutPriority(1)
                    .accessibilityHidden(true)
                Spacer(minLength: 16)
                marks
                Text("We match your selfie to your ID photo.")
                    .appText(.subhead, .onDarkSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AppLayout.cameraMargin)
                    .padding(.top, 14)
                    .accessibilityIdentifier("c05.caption")
            }
            .padding(.bottom, 62)
            // Larger text would push the oval off the screen.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
    }

    /// Three marks, a dash for the step in progress. Hidden while the selfie is checked.
    private var marks: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(index == stepNumber ? Color.accentButton : Color.white.opacity(0.4))
                    .frame(width: index == stepNumber ? 22 : 6, height: 6)
            }
        }
        .opacity(stepNumber == 3 ? 0 : 1)
        .accessibilityHidden(true)
    }
}

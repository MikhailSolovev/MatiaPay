import CaptureCore
import MatiaPayAPI
import SwiftUI

/// m03 Show gesture: the overlay on the live camera. No buttons: the way out is the sign or the countdown.
struct CheckoutShowGestureView: View {
    let amount: Money
    let gesture: HandGesture
    let gate: GestureGate.State
    /// How often another sign was shown in this payment.
    let wrongGestures: Int
    let deadline: Date
    let window: TimeInterval
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        CheckoutCameraFrame(amount: amount, isChecking: false) {
            Text(prompt)
                .appText(.prompt, .white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .dynamicTypeSize(.large)
                .padding(.horizontal, 8)
                .padding(.top, 20)
                .accessibilityIdentifier("m03.prompt")

            TimelineView(.animation(minimumInterval: reduceMotion ? 1 : nil)) { timeline in
                let left = max(0, deadline.timeIntervalSince(timeline.date))
                countdown(used: window > 0 ? 1 - left / window : 1, secondsLeft: Int(left.rounded(.up)))
            }
            .padding(.top, 20)

            Spacer(minLength: 12)

            Text("Not paying by face? Ask the cashier for another way.")
                .appText(.subhead, .white.opacity(0.72))
                .multilineTextAlignment(.center)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .padding(.horizontal, AppLayout.cameraMargin)
                .padding(.bottom, 6)
                .accessibilityIdentifier("m03.hint")
        }
    }

    private var prompt: String {
        switch gate {
        case .waitingForFace(.severalFaces): "One person at a time, please"
        case .waitingForFace: "Move your face into the frame"
        default: wrongGestures > 0 ? "That's a different sign. Show this one" : "Show this sign next to your face"
        }
    }

    /// The ring fills as time is used; the badge is the whole seconds left.
    private func countdown(used: Double, secondsLeft: Int) -> some View {
        ZStack {
            ProgressRing(progress: used)
                .frame(width: 132, height: 132)
                .accessibilityHidden(true)
            gestureIcon
                .iconBox(64)
                .foregroundStyle(.white)
                .frame(width: 108, height: 108)
                .appGlass(.clear, in: .circle)
                .accessibilityLabel("Show \(gestureName)")
                .accessibilityIdentifier("m03.gesture")
            Text("\(secondsLeft)")
                .appText(.headline, .ink)
                .dynamicTypeSize(.large)
                .frame(width: 40, height: 40)
                .background(.white.opacity(0.72), in: .circle)
                .offset(x: 60, y: -50)
                .accessibilityLabel("\(secondsLeft) seconds left")
                .accessibilityIdentifier("m03.seconds")
        }
    }

    private var gestureIcon: Image {
        switch gesture {
        case .thumbUp: .gestureThumbUp
        case .victory: .gestureVictory
        case .openPalm: .gestureOpenPalm
        case .pointingUp: .gesturePointingUp
        }
    }

    private var gestureName: String {
        switch gesture {
        case .thumbUp: "a thumbs up"
        case .victory: "a peace sign, two fingers up"
        case .openPalm: "an open hand"
        case .pointingUp: "one finger pointing up"
        }
    }
}

/// m04 Checking: from the evidence to the backend's answer. No buttons.
struct CheckoutCheckingView: View {
    let amount: Money
    @State private var livePersonTicked = false

    var body: some View {
        CheckoutCameraFrame(amount: amount, isChecking: true) {
            Spacer(minLength: 12)

            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    Spinner(size: 34, lineWidth: 4, tint: .white, track: .ringTrackOnDark)
                    Text("Checking…").appText(.statusTitle, .white)
                }
                VStack(alignment: .leading, spacing: 12) {
                    row("Gesture", done: true)
                    row("Live person", done: livePersonTicked)
                    row("Matching", done: false)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 24, leading: 24, bottom: 20, trailing: 24))
            .appGlass(.dark, in: .rect(cornerRadius: 38))
            .padding(.horizontal, AppLayout.margin)
            .padding(.bottom, 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Checking. Gesture, done. Live person, \(livePersonTicked ? "done" : "in progress"). Matching, in progress.")
            .accessibilityIdentifier("m04.status")
        }
        // The backend gives one answer for all checks and hides which one failed. The phone checked the
        // sign itself; the "Live person" tick is the mock's animation, not a result.
        .task {
            try? await Task.sleep(for: .milliseconds(800))
            livePersonTicked = !Task.isCancelled
        }
    }

    private func row(_ title: String, done: Bool) -> some View {
        HStack(spacing: 12) {
            if done {
                Image.checkmark
                    .fontWeight(.semibold)
                    .iconBox(28)
                    .foregroundStyle(Color.successOnDark)
            } else {
                Spinner(size: 28, lineWidth: 3, tint: .white.opacity(0.85), track: .ringTrackOnDark)
            }
            Text(title).appText(.bodyLargeEmphasis, done ? .white : .onDarkSecondary)
        }
    }
}

/// What m03 and m04 share, so the face oval does not move between them: the amount panel
/// (kept as an unseen spacer on m04), the oval with the dimmer around it, then the screen's own part.
private struct CheckoutCameraFrame<Content: View>: View {
    let amount: Money
    let isChecking: Bool
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Text("Pay \(amount.formatted())")
                .appText(.amountCustomer, .white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .dynamicTypeSize(.large)
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
                .appGlass(.dark, in: .rect(cornerRadius: 34))
                .padding(.horizontal, AppLayout.navInset)
                .padding(.top, 6)
                .opacity(isChecking ? 0 : 1)
                .accessibilityHidden(isChecking)
                .accessibilityIdentifier("m03.amount")
                // Above the dimmer of the oval below, which reaches far past its own frame.
                .zIndex(1)

            Capsule()
                .strokeBorder(isChecking ? Color.accentOnDark : Color.white.opacity(0.85), lineWidth: isChecking ? 3 : 2)
                .shadow(color: isChecking ? Color.accentOnDark.opacity(0.55) : .clear, radius: 14)
                .background { OvalDimmer().fill(Color.cameraDimmer, style: FillStyle(eoFill: true)) }
                .frame(width: 231, height: 300)
                .padding(.top, 27)
                .accessibilityHidden(true)

            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Everything around the oval, far past the frame: the screen outside the face is dimmed.
private struct OvalDimmer: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path(rect.insetBy(dx: -2000, dy: -2000))
        path.addPath(Capsule().path(in: rect))
        return path
    }
}

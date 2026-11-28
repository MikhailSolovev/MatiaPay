import CaptureKit
import MatiaPayAPI
import SwiftUI
import UIKit

extension CheckoutModel.State {
    /// m02-m07: everything but the keypad.
    var isOnTheCover: Bool {
        switch self {
        case .enteringAmount, .starting: false
        default: true
        }
    }

    /// The screens with a white status bar: the camera (m03, m04) and the green m05.
    fileprivate var isDark: Bool {
        switch self {
        case .showGesture, .checking, .paid: true
        default: false
        }
    }
}

/// The payment in progress, over the tab: m02 (a popup, the keypad shows through), then m03-m07.
struct CheckoutCoverView: View {
    let model: CheckoutModel

    var body: some View {
        ZStack {
            switch model.state {
            case .enteringAmount, .starting:
                Color.clear
            case .turnToCustomer, .showGesture, .checking:
                camera
            case .paid(let payment):
                CheckoutPaidView(amount: payment.amount, customerName: payment.customerDisplayName, done: model.done)
            case .confirmOnPhone:
                CheckoutConfirmOnPhoneView(
                    amount: model.payment?.amount ?? Money(minor: model.amount.minor),
                    connectionLost: model.connectionLost,
                    stopWaiting: model.stopWaiting
                )
            case .declined(let reason, let onPayersPhone):
                CheckoutDeclinedView(
                    reason: reason,
                    onPayersPhone: onPayersPhone,
                    isRetrying: model.isRetrying,
                    startError: model.startError,
                    tryAgain: model.tryAgain,
                    payAnotherWay: model.payAnotherWay
                )
            case .failed:
                CheckoutUnknownResultView(checkAgain: model.checkAgain, close: model.close)
            }
        }
        .presentationBackground(.clear)
        .preferredColorScheme(model.state.isDark ? .dark : .light)
        // A shake must not leave a payment, and m06 can wait for minutes: the screen stays on.
        .locksModeSwitch()
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    /// One camera from m02 to m04. Under the m02 popup it runs unseen.
    @ViewBuilder private var camera: some View {
        if let source = model.source {
            let amount = model.payment?.amount ?? Money(minor: model.amount.minor)
            let isTurning = model.state == .turnToCustomer
            CameraScreen(source: source) {
                if model.state == .checking {
                    CheckoutCheckingView(amount: amount)
                } else {
                    CheckoutShowGestureView(
                        amount: amount,
                        gesture: model.gesture,
                        gate: model.gate,
                        wrongGestures: model.wrongGestures,
                        deadline: model.deadline,
                        window: model.window
                    )
                }
            }
            .opacity(isTurning ? 0 : 1)
            .accessibilityHidden(isTurning)
            .animation(.easeOut(duration: 0.25), value: isTurning)
            .popup(isPresented: .constant(isTurning)) {
                IconCircle(icon: .turnPhone, diameter: 92, iconSize: 92)
                VStack(spacing: 8) {
                    Text("Turn the phone to your customer")
                        .appText(.title2, .ink)
                        .accessibilityIdentifier("m02.title")
                    Text("This closes by itself when the camera sees a face.")
                        .appText(.subhead, .inkSecondary)
                        .accessibilityIdentifier("m02.text")
                }
                // The whole width of the card takes the tap.
                Button(action: model.cancel) { Text("Cancel").frame(maxWidth: .infinity) }
                    .buttonStyle(.textLink)
                    .accessibilityIdentifier("m02.cancel")
            }
        }
    }
}

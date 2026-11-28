import SwiftUI

/// Entry point of the feature: c01 Welcome to c07 Face pay ready. It resumes at the step the
/// account is at, so it is also where "Delete my face data" and "Remove card" on c10 lead.
struct EnrolmentFlowView: View {
    let session: CustomerSession
    @Environment(AppEnvironment.self) private var app
    @State private var model: EnrolmentModel?

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            if let model {
                EnrolmentScreens(model: model)
            }
        }
        .onAppear {
            if model == nil { model = EnrolmentModel(session: session, dependencies: app.dependencies) }
        }
    }
}

private struct EnrolmentScreens: View {
    let model: EnrolmentModel

    var body: some View {
        Group {
            switch model.step {
            case .welcome: EnrolmentWelcomeView(model: model)
            case .consent: EnrolmentConsentView(model: model)
            case .idScan: IDScanView(model: model)
            case .selfie: SelfieView(model: model)
            case .linkCard: LinkCardView(model: model)
            case .ready: FacePayReadyView(model: model)
            case .idRejected, .idInReview, .selfieRejected, .faceInReview, .cameraDenied:
                EnrolmentNoticeView(model: model, step: model.step)
            }
        }
        // shortcut: the root pins the app to light, so dark status-bar text would sit on the dark camera
        // picture; it is hidden there. The mock's white status bar needs c03 and c05 in a full-screen
        // cover with .preferredColorScheme(.dark): do that if the hidden bar is not wanted.
        .statusBarHidden(model.step == .idScan || model.step == .selfie)
        // One alert for every failed call. Closing it only hides it; its buttons tell the model what to do.
        .alert(
            model.alert?.title ?? "",
            isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.hideAlert() } }),
            presenting: model.alert
        ) { _ in
            Button("Try again") { Task { await model.retry() } }
            Button("Cancel", role: .cancel) { model.dismissAlert() }
        } message: { alert in
            Text(alert.message)
        }
    }
}

#if DEBUG
#Preview("c01 Welcome") {
    EnrolmentPreview()
}

#Preview("c03 ID scan") {
    EnrolmentPreview(scenarios: "enrolment.atIDScan", "enrolment.documentNotRead")
}

#Preview("c05 Selfie") {
    EnrolmentPreview(scenarios: "enrolment.atSelfie", "enrolment.selfieNotCompleted")
}

#Preview("c06 Link card") {
    EnrolmentPreview(scenarios: "enrolment.atCard")
}

private struct EnrolmentPreview: View {
    @State private var app: AppEnvironment
    @State private var session: CustomerSession

    init(scenarios: String...) {
        let demo = Demo()
        scenarios.forEach { demo.apply(scenario: $0) }
        let app = AppEnvironment(demo: demo)
        _app = State(initialValue: app)
        _session = State(initialValue: CustomerSession(api: app.dependencies.customer))
    }

    var body: some View {
        ZStack {
            if session.stage == .enrolment { EnrolmentFlowView(session: session) }
        }
        .task { await session.load() }
        .environment(app)
    }
}
#endif

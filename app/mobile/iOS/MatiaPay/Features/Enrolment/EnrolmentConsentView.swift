import SwiftUI

/// c02 Consent: three separate opt-ins, all off at first. "Continue" works when all three are on.
struct EnrolmentConsentView: View {
    let model: EnrolmentModel
    @State private var given: Set<EnrolmentConsent> = []
    @State private var explained: EnrolmentConsent?

    private var allGiven: Bool { given.count == EnrolmentConsent.allCases.count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Before we start")
                    .appText(.largeTitle, .ink)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("c02.title")
                Text("Turn on each item to continue. Nothing is collected until you do.")
                    .appText(.subhead, .inkSecondary)
                    .padding(.top, AppLayout.titleGap)
                    .accessibilityIdentifier("c02.subtitle")
                VStack(spacing: AppLayout.cardGap) {
                    ForEach(EnrolmentConsent.allCases) { item in
                        card(item)
                    }
                }
                .padding(.top, 22)
                Text("You can delete your face data anytime from the menu in the app.")
                    .appText(.footnote, .inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 18)
                    .accessibilityIdentifier("c02.footnote")
            }
            .padding(.horizontal, AppLayout.margin)
            .padding(.top, AppLayout.navGap)
            .padding(.bottom, AppLayout.margin)
            // While the consent is being sent nothing on the screen may change.
            .allowsHitTesting(!model.isBusy)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            EnrolmentBackBar(identifier: "c02.back") { model.close() }
        }
        .screenBackground()
        .bottomBar {
            Button("Continue") { Task { await model.giveConsent(to: given) } }
                .buttonStyle(.primary(isLoading: model.isBusy))
                .disabled(!allGiven)
                .accessibilityHint(allGiven ? "" : "Turn on all three items to continue")
                .accessibilityIdentifier("c02.continue")
        }
        .sheet(item: $explained) { item in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(item.title)
                        .appText(.title2, .ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("c02.learnMore.title")
                    Text(item.details)
                        .appText(.body, .inkSecondary)
                        .accessibilityIdentifier("c02.learnMore.text")
                    Button("Close") { explained = nil }
                        .buttonStyle(.textLink)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("c02.learnMore.close")
                }
                .padding(.horizontal, 23)
                .padding(.top, 36)
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func card(_ item: EnrolmentConsent) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    IconTile(item.icon)
                    // The switch carries the title for VoiceOver: one element that says what is agreed to.
                    Text(item.title)
                        .appText(.headline, .ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                    Toggle(item.title, isOn: Binding(
                        get: { given.contains(item) },
                        set: { isOn in
                            if isOn { given.insert(item) } else { given.remove(item) }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.consent)
                    .accessibilityHint(item.text)
                    .accessibilityIdentifier("c02.toggle.\(item.rawValue)")
                }
                .frame(minHeight: 44)
                Text(item.text)
                    .appText(.subhead, .inkSecondary)
                    .padding(.top, 7)
                    .accessibilityIdentifier("c02.text.\(item.rawValue)")
                Button("Learn more") { explained = item }
                    .buttonStyle(.textLink(.footnote))
                    .padding(.top, 6)
                    .accessibilityLabel("Learn more about \(item.title)")
                    .accessibilityIdentifier("c02.learnMore.\(item.rawValue)")
            }
        }
    }
}

// The wording is a draft until legal review; `EnrolmentModel.consentTextVersion` changes with it.
private extension EnrolmentConsent {
    var icon: Image {
        switch self {
        case .faceData: .faceScan
        case .governmentID: .idCard
        case .enrolmentPhoto: .photo
        }
    }

    var title: String {
        switch self {
        case .faceData: "Face data"
        case .governmentID: "Government ID"
        case .enrolmentPhoto: "Enrolment photo"
        }
    }

    var text: String {
        switch self {
        case .faceData: "We turn your selfie into a face template to recognise you at checkout."
        case .governmentID: "We check your ID once, so each person has only one account."
        case .enrolmentPhoto: "Kept encrypted, so we can update your template when our technology improves."
        }
    }

    /// The "Learn more" sheet.
    var details: String {
        switch self {
        case .faceData:
            "A face template is a list of numbers that describes your face. At a shop, the camera picture is compared with it to recognise you. You can delete it anytime from the menu in the app; face pay then stops."
        case .governmentID:
            "We read the lines at the bottom of your passport or ID card and its photo once, when you sign up. We keep a protected key of the document number, so one document opens only one account, and we compare your selfie with the photo."
        case .enrolmentPhoto:
            "Your enrolment photo is kept encrypted and is used only to make a new face template when our technology changes, so you do not have to sign up again. It is deleted together with your face data."
        }
    }
}

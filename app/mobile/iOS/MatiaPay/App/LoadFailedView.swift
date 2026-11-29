import MatiaPayAPI
import SwiftUI

/// Full-screen "could not load" state with a retry, for a screen whose first load failed.
struct LoadFailedView: View {
    let error: APIError
    let retry: () async -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "wifi.exclamationmark")
                .iconBox(44)
                .foregroundStyle(Color.inkSecondary)
                .accessibilityHidden(true)
            Text(error.title)
                .appText(.title2, .ink)
                .padding(.top, 16)
                .accessibilityIdentifier("loadFailed.title")
            Text(error.advice)
                .appText(.subhead, .inkSecondary)
                .padding(.top, AppLayout.titleGap)
            Button("Try again") { Task { await retry() } }
                .buttonStyle(.textLink)
                .padding(.top, 12)
                .accessibilityIdentifier("loadFailed.retry")
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, AppLayout.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension APIError {
    /// One short line for the person, never the server's own text.
    var title: String {
        switch self {
        case .unavailable, .timedOut: "Can't reach MatiaPay"
        case .unauthenticated: "You're signed out"
        default: "Something went wrong"
        }
    }

    var advice: String {
        switch self {
        case .unavailable, .timedOut: "Check your connection and try again."
        case .unauthenticated: "This app is not set up for an account yet."
        default: "Please try again in a moment."
        }
    }
}

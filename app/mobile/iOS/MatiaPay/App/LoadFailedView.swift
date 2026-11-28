import MatiaPayAPI
import SwiftUI

/// Full-screen "could not load" state with a retry, for a screen whose first load failed.
struct LoadFailedView: View {
    let error: APIError
    let retry: () async -> Void

    var body: some View {
        ContentUnavailableView {
            Label(error.title, systemImage: "wifi.exclamationmark")
        } description: {
            Text(error.advice)
        } actions: {
            Button("Try again") { Task { await retry() } }
                .accessibilityIdentifier("loadFailed.retry")
        }
        .accessibilityIdentifier("loadFailed")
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

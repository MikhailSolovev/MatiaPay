import MatiaPayAPI
import SwiftUI

/// The customer's account as the backend has it, and which half of customer mode is on screen.
@MainActor
@Observable
final class CustomerSession {
    enum Stage: Equatable {
        /// The first GetAccount has not answered yet.
        case loading
        case failed(APIError)
        /// c01-c07, until the customer leaves c07.
        case enrolment
        /// c10 and what opens from it.
        case home
    }

    private let api: any CustomerAPI
    private(set) var stage = Stage.loading
    /// The last answer of GetAccount.
    private(set) var account = Account()

    init(api: any CustomerAPI) {
        self.api = api
    }

    /// First load, and "Try again" after a failed one.
    func load() async {
        stage = .loading
        do {
            account = try await api.account()
            stage = account.facePayEnabled ? .home : .enrolment
        } catch {
            stage = error == .cancelled ? .loading : .failed(error)
        }
    }

    /// Reads the account again without changing the stage, e.g. while a card is being linked.
    @discardableResult
    func refresh() async throws(APIError) -> Account {
        account = try await api.account()
        return account
    }

    /// From c07 "Face pay ready".
    func enterHome() {
        stage = .home
    }

    /// From home after "Remove card" or "Delete my face data": face pay is off, so enrolment resumes.
    func accountChanged() async {
        guard let account = try? await api.account() else { return }
        self.account = account
        if !account.facePayEnabled { stage = .enrolment }
    }
}

#if DEBUG
import Foundation

/// JCC's screens against the local stand-in gateway (app/backend/jccstandin, tech 0026).
/// JCC's SDK only talks to a real gateway, so the card form is the stand-in's own page in a web view.
/// The bank's 3-D Secure check has no screen at all: the payer's confirmation on c08 is the answer.
/// Debug builds only: a release build always opens JCC's form and the bank's page.
@MainActor
final class JCCStandIn: JCCScreens {
    private let gateway: String
    private let pages: JCCGateway

    init(gateway: String, returnHost: String) {
        self.gateway = gateway
        pages = JCCGateway(gateway: gateway, returnHost: returnHost)
    }

    func addCard(orderID: String) async -> JCCOutcome {
        guard let form = Self.cardForm(gateway: gateway, orderID: orderID) else { return .cancelled }

        return await pages.openPage(form)
    }

    func passThreeDSecure(orderID: String) async -> JCCOutcome {
        // Nothing reached the stand-in: the payment still waits, so the customer can confirm again.
        guard let request = Self.bankConfirmation(gateway: gateway, orderID: orderID),
              let (_, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode
        else { return .cancelled }

        // 204: confirmed. 409: answered already, or out of time. Either way the backend knows how the payment ended.
        return status == 204 || status == 409 ? .finished(bankMessage: nil) : .cancelled
    }

    nonisolated static func cardForm(gateway: String, orderID: String) -> URL? {
        var form = URLComponents(string: gateway + "/standin/card.html")
        form?.queryItems = [URLQueryItem(name: "mdOrder", value: orderID)]

        return form?.url
    }

    /// The call that stands for the bank's check: the payer confirmed the payment of this order.
    nonisolated static func bankConfirmation(gateway: String, orderID: String) -> URLRequest? {
        guard let address = URL(string: gateway + "/standin/bank") else { return nil }

        var form = URLComponents()
        form.queryItems = [URLQueryItem(name: "order", value: orderID), URLQueryItem(name: "answer", value: "yes")]

        var request = URLRequest(url: address)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form.percentEncodedQuery?.data(using: .utf8)

        return request
    }
}
#endif

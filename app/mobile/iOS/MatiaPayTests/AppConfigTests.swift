import Foundation
import Testing

@testable import MatiaPay

@Suite struct AppConfigTests {
    private let info: [String: Any] = [
        "MatiaPayAPIHost": "api.example.com",
        "MatiaPayAPIPort": "443",
        "MatiaPayAPITLS": "YES",
        "MatiaPayMerchantToken": "merchant-token",
        "MatiaPayCustomerToken": "customer-token",
        "MatiaPayJCCGateway": "https://gateway.example/payment",
        "MatiaPayJCCStandIn": "NO",
    ]

    @Test func readsInfoPlistValues() {
        let config = AppConfig(info: info, environment: [:])

        #expect(config == AppConfig(apiHost: "api.example.com", apiPort: 443, apiTLS: true, merchantToken: "merchant-token", customerToken: "customer-token", jccGateway: "https://gateway.example/payment", jccStandIn: false))
    }

    @Test func environmentWinsOverInfoPlist() {
        let config = AppConfig(info: info, environment: ["MATIAPAY_API_HOST": "127.0.0.1", "MATIAPAY_API_PORT": "8080", "MATIAPAY_API_TLS": "NO", "MATIAPAY_JCC_STAND_IN": "YES"])

        #expect(config == AppConfig(apiHost: "127.0.0.1", apiPort: 8080, apiTLS: false, merchantToken: "merchant-token", customerToken: "customer-token", jccGateway: "https://gateway.example/payment", jccStandIn: true))
    }

    @Test func standInCardFormIsAPageOfTheGateway() {
        let form = JCCStandIn.cardForm(gateway: "http://mac.local:8081/payment", orderID: "a1 b2")

        #expect(form?.absoluteString == "http://mac.local:8081/payment/standin/card.html?mdOrder=a1%20b2")
    }

    @Test func standInBankCheckIsOneConfirmingCall() throws {
        let request = try #require(JCCStandIn.bankConfirmation(gateway: "http://mac.local:8081/payment", orderID: "a1b2"))

        #expect(request.url?.absoluteString == "http://mac.local:8081/payment/standin/bank")
        #expect(request.httpMethod == "POST")
        #expect(request.httpBody == Data("order=a1b2&answer=yes".utf8))
    }
}

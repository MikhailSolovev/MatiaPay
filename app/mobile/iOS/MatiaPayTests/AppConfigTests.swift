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
    ]

    @Test func readsInfoPlistValues() {
        let config = AppConfig(info: info, environment: [:])

        #expect(config == AppConfig(apiHost: "api.example.com", apiPort: 443, apiTLS: true, merchantToken: "merchant-token", customerToken: "customer-token", jccGateway: "https://gateway.example/payment"))
    }

    @Test func environmentWinsOverInfoPlist() {
        let config = AppConfig(info: info, environment: ["MATIAPAY_API_HOST": "127.0.0.1", "MATIAPAY_API_PORT": "8080", "MATIAPAY_API_TLS": "NO"])

        #expect(config == AppConfig(apiHost: "127.0.0.1", apiPort: 8080, apiTLS: false, merchantToken: "merchant-token", customerToken: "customer-token", jccGateway: "https://gateway.example/payment"))
    }
}

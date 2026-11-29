import Foundation

/// Runtime configuration. The values come from Config/*.xcconfig through Config/Info.plist.
/// A process environment variable with the xcconfig name wins, which is how UI tests
/// point the app at another backend.
struct AppConfig: Equatable, Sendable {
    var apiHost: String
    var apiPort: Int
    var apiTLS: Bool
    var merchantToken: String
    var customerToken: String
    /// JCC's gateway, e.g. "https://gateway-test.jcc.com.cy/payment".
    var jccGateway: String
    /// The gateway is the local stand-in, which has a test card form of its own (tech 0026).
    var jccStandIn: Bool
}

extension AppConfig {
    static let current = AppConfig(
        info: Bundle.main.infoDictionary ?? [:],
        environment: ProcessInfo.processInfo.environment
    )

    init(info: [String: Any], environment: [String: String]) {
        func value(_ infoKey: String, _ environmentKey: String) -> String {
            environment[environmentKey] ?? info[infoKey] as? String ?? ""
        }
        self.init(
            apiHost: value("MatiaPayAPIHost", "MATIAPAY_API_HOST"),
            apiPort: Int(value("MatiaPayAPIPort", "MATIAPAY_API_PORT")) ?? 0,
            apiTLS: value("MatiaPayAPITLS", "MATIAPAY_API_TLS") == "YES",
            merchantToken: value("MatiaPayMerchantToken", "MATIAPAY_MERCHANT_TOKEN"),
            customerToken: value("MatiaPayCustomerToken", "MATIAPAY_CUSTOMER_TOKEN"),
            jccGateway: value("MatiaPayJCCGateway", "MATIAPAY_JCC_GATEWAY"),
            jccStandIn: value("MatiaPayJCCStandIn", "MATIAPAY_JCC_STAND_IN") == "YES"
        )
    }
}

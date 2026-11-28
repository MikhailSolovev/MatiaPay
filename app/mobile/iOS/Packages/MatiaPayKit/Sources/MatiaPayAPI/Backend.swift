import GRPCCore
import GRPCNIOTransportHTTP2TransportServices
import MatiaPayProto

/// Where the backend is and who is calling.
public struct BackendConfig: Sendable {
  public var host: String
  public var port: Int
  /// false only for a local run of app/backend/core, which listens in plaintext.
  public var tls: Bool
  // shortcut: static bearer tokens (tech 0015, 0018), replace with sign-in tokens when sign-in is designed.
  public var merchantToken: String
  public var customerToken: String

  public init(host: String, port: Int, tls: Bool, merchantToken: String, customerToken: String) {
    self.host = host
    self.port = port
    self.tls = tls
    self.merchantToken = merchantToken
    self.customerToken = customerToken
  }
}

/// One HTTP/2 connection to the backend and the five generated clients on top of it.
/// Sendable: keep one for the whole app (for example in the SwiftUI environment) and call it from any actor.
public final class Backend: Sendable {
  /// Network.framework transport: the one to use on iOS.
  public typealias Transport = HTTP2ClientTransport.TransportServices

  // Merchant mode ("Take payments").
  public let merchantPayments: Matiapay_Client_Merchant_Payments_V1_PaymentService.Client<Transport>
  // Customer mode ("Pay with my face").
  public let enrolment: Matiapay_Client_Customer_Enrolment_V1_EnrolmentService.Client<Transport>
  public let account: Matiapay_Client_Customer_Account_V1_AccountService.Client<Transport>
  public let card: Matiapay_Client_Customer_Card_V1_CardService.Client<Transport>
  public let customerPayments: Matiapay_Client_Customer_Payments_V1_PaymentService.Client<Transport>

  private let grpc: GRPCClient<Transport>

  /// Evidence and enrolment requests carry JPEG frames; the server takes up to 8 MiB (tech 0002).
  public static let maxMessageBytes = 8 << 20

  /// Opens no connection yet: that happens in `run()`.
  public init(_ config: BackendConfig) throws {
    let transport = try HTTP2ClientTransport.TransportServices(
      // .dns takes a host name or an IP literal such as "127.0.0.1".
      target: .dns(host: config.host, port: config.port),
      // .tls = system trust roots, full certificate and host name verification.
      transportSecurity: config.tls ? .tls : .plaintext,
      // Defaults for every method (empty service name); a call's own CallOptions win over them.
      serviceConfig: ServiceConfig(methodConfig: [
        MethodConfig(
          names: [MethodConfig.Name(service: "")],
          timeout: .seconds(10),
          maxRequestMessageBytes: Self.maxMessageBytes,
          maxResponseMessageBytes: Self.maxMessageBytes
        )
      ])
    )
    self.grpc = GRPCClient(
      transport: transport,
      interceptors: [BearerAuth(merchantToken: config.merchantToken, customerToken: config.customerToken)]
    )
    self.merchantPayments = .init(wrapping: grpc)
    self.enrolment = .init(wrapping: grpc)
    self.account = .init(wrapping: grpc)
    self.card = .init(wrapping: grpc)
    self.customerPayments = .init(wrapping: grpc)
  }

  /// Keeps the connection alive, reconnecting when it drops. Call it exactly once, from a task
  /// that lives as long as the app. Returns after `shutdown()`; cancel the task to drop calls in flight.
  public func run() async throws {
    try await grpc.runConnections()
  }

  /// Lets calls in flight finish, refuses new ones, then `run()` returns. The object cannot be reused.
  public func shutdown() {
    grpc.beginGracefulShutdown()
  }
}

extension CallOptions {
  /// For the calls that upload JPEG frames or wait for the face check and the card charge:
  /// SubmitPaymentEvidence, SubmitIdDocument, SubmitSelfie, ConfirmPayment, RefundPayment.
  public static let slow: CallOptions = {
    var options = CallOptions.defaults
    options.timeout = .seconds(30)
    return options
  }()
}

/// Adds "authorization: Bearer <token>" to every call: the merchant token for
/// matiapay.client.merchant.*, the customer token for matiapay.client.customer.*,
/// the same split the server's auth interceptors make.
struct BearerAuth: ClientInterceptor {
  let merchantToken: String
  let customerToken: String

  func intercept<Input: Sendable, Output: Sendable>(
    request: StreamingClientRequest<Input>,
    context: ClientContext,
    next: @concurrent (StreamingClientRequest<Input>, ClientContext) async throws -> StreamingClientResponse<Output>
  ) async throws -> StreamingClientResponse<Output> {
    var request = request
    let isMerchant = context.descriptor.service.fullyQualifiedService.hasPrefix("matiapay.client.merchant.")
    request.metadata.replaceOrAddString(
      "Bearer \(isMerchant ? merchantToken : customerToken)",
      forKey: "authorization"
    )
    return try await next(request, context)
  }
}

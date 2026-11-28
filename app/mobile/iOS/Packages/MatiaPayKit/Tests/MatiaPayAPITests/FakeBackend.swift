import Foundation
import GRPCCore
import GRPCNIOTransportHTTP2TransportServices
import MatiaPayProto
import SwiftProtobuf

@testable import MatiaPayAPI

// A stand-in for app/backend/core that runs in the test process on a free loopback port.
// It answers with what it received, so the tests can see what really went over the wire.

struct FakeAccountService: Matiapay_Client_Customer_Account_V1_AccountService.ServiceProtocol {
  func getAccount(
    request: ServerRequest<Matiapay_Client_Customer_Account_V1_GetAccountRequest>,
    context: ServerContext
  ) async throws -> ServerResponse<Matiapay_Client_Customer_Account_V1_GetAccountResponse> {
    var response = Matiapay_Client_Customer_Account_V1_GetAccountResponse()
    response.account.displayName = request.metadata[stringValues: "authorization"].joined(separator: "|")
    return ServerResponse(message: response)
  }

  // Never answers in time: for the timeout and the cancel tests.
  func deleteFaceData(
    request: ServerRequest<Matiapay_Client_Customer_Account_V1_DeleteFaceDataRequest>,
    context: ServerContext
  ) async throws -> ServerResponse<Matiapay_Client_Customer_Account_V1_DeleteFaceDataResponse> {
    try await Task.sleep(for: .seconds(5))
    return ServerResponse(message: .init())
  }
}

struct FakeMerchantPayments: Matiapay_Client_Merchant_Payments_V1_PaymentService.ServiceProtocol {
  func startPayment(
    request: ServerRequest<Matiapay_Client_Merchant_Payments_V1_StartPaymentRequest>,
    context: ServerContext
  ) async throws -> ServerResponse<Matiapay_Client_Merchant_Payments_V1_StartPaymentResponse> {
    var response = Matiapay_Client_Merchant_Payments_V1_StartPaymentResponse()
    response.payment.id = "MP-TEST-0001"
    response.payment.amount = request.message.amount
    response.payment.status = .awaitingEvidence
    response.payment.customerDisplayName = request.metadata[stringValues: "authorization"].joined(separator: "|")
    response.payment.createdAt = Google_Protobuf_Timestamp(seconds: 1_800_000_000)
    response.gesture = .victory
    response.expiresAt = Google_Protobuf_Timestamp(seconds: 1_800_000_060)
    return ServerResponse(message: response)
  }

  // Answers with the number of JPEG bytes that arrived.
  func submitPaymentEvidence(
    request: ServerRequest<Matiapay_Client_Merchant_Payments_V1_SubmitPaymentEvidenceRequest>,
    context: ServerContext
  ) async throws -> ServerResponse<Matiapay_Client_Merchant_Payments_V1_SubmitPaymentEvidenceResponse> {
    var response = Matiapay_Client_Merchant_Payments_V1_SubmitPaymentEvidenceResponse()
    response.payment.id = "\(request.message.evidence.frames.reduce(0) { $0 + $1.jpeg.count })"
    return ServerResponse(message: response)
  }

  // The payment id picks the status code, with the texts the Go core uses.
  func getPayment(
    request: ServerRequest<Matiapay_Client_Merchant_Payments_V1_GetPaymentRequest>,
    context: ServerContext
  ) async throws -> ServerResponse<Matiapay_Client_Merchant_Payments_V1_GetPaymentResponse> {
    switch request.message.paymentID {
    case "unauthenticated": throw RPCError(code: .unauthenticated, message: "unknown token")
    case "invalid": throw RPCError(code: .invalidArgument, message: "validation error: payment_id: value is required")
    case "missing": throw RPCError(code: .notFound, message: "payment not found")
    case "pending": throw RPCError(code: .unavailable, message: "the card payment is still in progress: ask for the payment again")
    case "internal": throw RPCError(code: .internalError, message: "internal error")
    case "slow":
      try await Task.sleep(for: .milliseconds(600))
      return ServerResponse(message: .init())
    default: return ServerResponse(message: .init())
    }
  }

  // page_token "big" gets a 5 MiB answer: over the transport's 4 MiB default.
  func listPayments(
    request: ServerRequest<Matiapay_Client_Merchant_Payments_V1_ListPaymentsRequest>,
    context: ServerContext
  ) async throws -> ServerResponse<Matiapay_Client_Merchant_Payments_V1_ListPaymentsResponse> {
    var response = Matiapay_Client_Merchant_Payments_V1_ListPaymentsResponse()
    if request.message.pageToken == "big" {
      response.nextPageToken = String(repeating: "x", count: 5 << 20)
    }
    return ServerResponse(message: response)
  }

  func refundPayment(
    request: ServerRequest<Matiapay_Client_Merchant_Payments_V1_RefundPaymentRequest>,
    context: ServerContext
  ) async throws -> ServerResponse<Matiapay_Client_Merchant_Payments_V1_RefundPaymentResponse> {
    throw RPCError(code: .failedPrecondition, message: "only a paid payment can be refunded")
  }
}

/// Starts the fake server, hands its port to `body`, stops it afterwards.
func withFakeServer<T: Sendable>(_ body: (_ port: Int) async throws -> T) async throws -> T {
  let transport = HTTP2ServerTransport.TransportServices(
    address: .ipv4(host: "127.0.0.1", port: 0),
    transportSecurity: .plaintext,
    // Like the Go core: grpc.MaxRecvMsgSize(8 << 20).
    config: .defaults { $0.rpc.maxRequestPayloadSize = 8 << 20 }
  )
  return try await withGRPCServer(
    transport: transport,
    services: [FakeAccountService(), FakeMerchantPayments()]
  ) { server in
    try await body(server.listeningAddress!.ipv4!.port)
  }
}

/// A `Backend` connected to the fake server, the way the app uses it.
func withBackend<T: Sendable>(_ body: (Backend) async throws -> T) async throws -> T {
  try await withFakeServer { port in
    try await withBackend(port: port, body)
  }
}

func withBackend<T: Sendable>(
  host: String = "127.0.0.1",
  port: Int,
  _ body: (Backend) async throws -> T
) async throws -> T {
  let backend = try Backend(
    BackendConfig(host: host, port: port, tls: false, merchantToken: "m-token", customerToken: "c-token")
  )
  return try await withThrowingDiscardingTaskGroup { group in
    group.addTask { try await backend.run() }
    defer { backend.shutdown() }
    return try await body(backend)
  }
}

/// What the call failed with, or nil when it succeeded.
func failure(_ call: () async throws -> some Sendable) async -> APIError? {
  do {
    _ = try await call()
    return nil
  } catch {
    return APIError(error)
  }
}

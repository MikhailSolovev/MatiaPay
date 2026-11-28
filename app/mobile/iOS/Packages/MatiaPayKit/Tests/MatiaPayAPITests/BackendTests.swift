import Foundation
import GRPCCore
import GRPCNIOTransportHTTP2TransportServices
import MatiaPayProto
import Testing

@testable import MatiaPayAPI

@Test func eachModeSendsItsOwnBearerToken() async throws {
  try await withBackend { backend in
    let account = try await backend.account.getAccount(.init()).account
    #expect(account.displayName == "Bearer c-token")

    let started = try await backend.merchantPayments.startPayment(.with { $0.amount = Money(minor: 1250) })
    #expect(started.payment.customerDisplayName == "Bearer m-token")
  }
}

@Test func responseFieldsConvertToAppValues() async throws {
  try await withBackend { backend in
    let started = try await backend.merchantPayments.startPayment(.with { $0.amount = Money(minor: 1250) })

    #expect(started.payment.id == "MP-TEST-0001")
    #expect(started.payment.amount.decimal == Decimal(string: "12.5"))
    #expect(started.payment.amount.formatted(locale: Locale(identifier: "en_IE")) == "€12.50")
    #expect(started.payment.status == .awaitingEvidence)
    #expect(!started.payment.status.isFinal)
    #expect(started.gesture == .victory)
    #expect(started.payment.createdDate == Date(timeIntervalSince1970: 1_800_000_000))
    #expect(started.hasExpiresAt)
    #expect(started.expiresAt.date == Date(timeIntervalSince1970: 1_800_000_060))
    // A message field the server left out reads as an empty message, not nil.
    #expect(started.payment.hasAmount)
    #expect(Matiapay_Client_Merchant_Payments_V1_GetPaymentResponse().hasPayment == false)
    #expect(Matiapay_Client_Merchant_Payments_V1_GetPaymentResponse().payment.createdDate == nil)
  }
}

@Test func sixMebibytesOfFramesGoThrough() async throws {
  try await withBackend { backend in
    var request = Matiapay_Client_Merchant_Payments_V1_SubmitPaymentEvidenceRequest()
    request.paymentID = "MP-TEST-0001"
    request.evidence.frames = (0..<3).map { _ in .with { $0.jpeg = Data(count: 2 << 20) } }
    request.evidence.gesture = .victory
    request.evidence.gestureScore = 0.93

    let payment = try await backend.merchantPayments.submitPaymentEvidence(request, options: .slow).payment
    #expect(payment.id == "\(6 << 20)")
  }
}

@Test func aRequestOverTheServerLimitFails() async throws {
  try await withBackend { backend in
    var request = Matiapay_Client_Merchant_Payments_V1_SubmitPaymentEvidenceRequest()
    request.evidence.frames = (0..<3).map { _ in .with { $0.jpeg = Data(count: 3 << 20) } }  // 9 MiB

    let error = await failure { try await backend.merchantPayments.submitPaymentEvidence(request, options: .slow) }
    print("9 MiB request ->", error as Any)
    #expect(error != nil)
  }
}

@Test func aFiveMebibyteResponseGoesThrough() async throws {
  try await withBackend { backend in
    let page = try await backend.merchantPayments.listPayments(.with { $0.pageToken = "big" })
    #expect(page.nextPageToken.utf8.count == 5 << 20)
  }
}

@Test func perCallTimeoutBecomesTimedOut() async throws {
  try await withBackend { backend in
    var options = CallOptions.defaults
    options.timeout = .milliseconds(200)

    let clock = ContinuousClock()
    let started = clock.now
    let error = await failure { try await backend.account.deleteFaceData(.init(), options: options) }
    #expect(error == .timedOut)
    #expect(clock.now - started < .seconds(2))
  }
}

@Test func cancellingTheTaskCancelsTheCall() async throws {
  try await withBackend { backend in
    let call = Task { () -> String in
      do {
        _ = try await backend.account.deleteFaceData(.init())
        return "no error"
      } catch {
        return "\(type(of: error)): \(error) -> \(APIError(error))"
      }
    }
    try await Task.sleep(for: .milliseconds(200))
    let clock = ContinuousClock()
    let cancelledAt = clock.now
    call.cancel()
    let outcome = await call.value
    print("cancelled task ->", outcome, "after", clock.now - cancelledAt)
    #expect(outcome.hasSuffix("-> cancelled"))
  }
}

@Test func statusCodesBecomeAPIErrors() async throws {
  try await withBackend { backend in
    let expected: [(String, APIError)] = [
      ("unauthenticated", .unauthenticated),
      ("invalid", .invalidRequest("validation error: payment_id: value is required")),
      ("missing", .notFound),
      ("pending", .unavailable("the card payment is still in progress: ask for the payment again")),
      ("internal", .server(code: "internalError", message: "internal error")),
    ]
    for (paymentID, error) in expected {
      let got = await failure { try await backend.merchantPayments.getPayment(.with { $0.paymentID = paymentID }) }
      #expect(got == error)
    }

    let refund = await failure { try await backend.merchantPayments.refundPayment(.with { $0.paymentID = "MP-1" }) }
    #expect(refund == .notAllowedNow("only a paid payment can be refunded"))

    // The fake server has no CardService: what a call to an RPC the server does not have looks like.
    let card = await failure { try await backend.card.startCardLink(.init()) }
    print("unknown service ->", card as Any)
  }
}

@Test func noServerIsUnavailable() async throws {
  // Nothing listens on port 1.
  try await withBackend(port: 1) { backend in
    let clock = ContinuousClock()
    let started = clock.now
    let error = await failure { try await backend.account.getAccount(.init()) }
    print("no server ->", error as Any, "after", clock.now - started)
    guard case .unavailable = error else {
      Issue.record("expected .unavailable, got \(String(describing: error))")
      return
    }
  }
}

// Which CallOptions field lifts the client's limit on the size of a RESPONSE.
@Test func transportReadsTheResponseLimitFromMaxRequestMessageBytes() async throws {
  try await withFakeServer { port in
    let transport = try HTTP2ClientTransport.TransportServices(
      target: .dns(host: "127.0.0.1", port: port),
      transportSecurity: .plaintext
    )
    try await withGRPCClient(transport: transport) { grpc in
      let payments = Matiapay_Client_Merchant_Payments_V1_PaymentService.Client(wrapping: grpc)
      let big = Matiapay_Client_Merchant_Payments_V1_ListPaymentsRequest.with { $0.pageToken = "big" }

      let byDefault = await failure { try await payments.listPayments(big) }
      print("5 MiB response, default options ->", byDefault as Any)

      var response = CallOptions.defaults
      response.maxResponseMessageBytes = 8 << 20
      let withResponseLimit = await failure { try await payments.listPayments(big, options: response) }
      print("5 MiB response, maxResponseMessageBytes = 8 MiB ->", withResponseLimit as Any)

      var request = CallOptions.defaults
      request.maxRequestMessageBytes = 8 << 20
      let withRequestLimit = await failure { try await payments.listPayments(big, options: request) }
      print("5 MiB response, maxRequestMessageBytes = 8 MiB ->", withRequestLimit as Any)

      #expect(byDefault != nil)
      #expect(withRequestLimit == nil)

      // The other direction: with no options at all the client sends a 6 MiB REQUEST.
      var evidence = Matiapay_Client_Merchant_Payments_V1_SubmitPaymentEvidenceRequest()
      evidence.evidence.frames = (0..<3).map { _ in .with { $0.jpeg = Data(count: 2 << 20) } }
      let sent = try await payments.submitPaymentEvidence(evidence).payment
      #expect(sent.id == "\(6 << 20)")
    }
  }
}

// What forgetting `backend.run()` looks like: the call waits and ends with its timeout.
@Test func withoutRunACallWaitsForItsTimeout() async throws {
  try await withFakeServer { port in
    let backend = try Backend(
      BackendConfig(host: "127.0.0.1", port: port, tls: false, merchantToken: "m", customerToken: "c")
    )
    var options = CallOptions.defaults
    options.timeout = .milliseconds(300)
    let error = await failure { try await backend.account.getAccount(.init(), options: options) }
    print("call without run() ->", error as Any)
    #expect(error == .timedOut)
  }
}

// The default timeout of the service config applies, and a call's own timeout wins even when it is longer.
@Test func aCallsOwnTimeoutWinsOverTheDefault() async throws {
  try await withFakeServer { port in
    let transport = try HTTP2ClientTransport.TransportServices(
      target: .dns(host: "127.0.0.1", port: port),
      transportSecurity: .plaintext,
      serviceConfig: ServiceConfig(methodConfig: [
        MethodConfig(names: [MethodConfig.Name(service: "")], timeout: .milliseconds(200))
      ])
    )
    try await withGRPCClient(transport: transport) { grpc in
      let payments = Matiapay_Client_Merchant_Payments_V1_PaymentService.Client(wrapping: grpc)
      let slow = Matiapay_Client_Merchant_Payments_V1_GetPaymentRequest.with { $0.paymentID = "slow" }  // answers after 600 ms

      let byDefault = await failure { try await payments.getPayment(slow) }
      #expect(byDefault == .timedOut)

      var longer = CallOptions.defaults
      longer.timeout = .seconds(3)
      let withOwnTimeout = await failure { try await payments.getPayment(slow, options: longer) }
      #expect(withOwnTimeout == nil)
    }
  }
}

// The Go core listens on 127.0.0.1 only (IPv4); "localhost" also resolves to ::1.
@Test func localhostReachesAnIPv4OnlyServer() async throws {
  try await withFakeServer { port in
    try await withBackend(host: "localhost", port: port) { backend in
      let clock = ContinuousClock()
      let started = clock.now
      let account = try await backend.account.getAccount(.init()).account
      print("host \"localhost\" -> answered after", clock.now - started)
      #expect(account.displayName == "Bearer c-token")
    }
  }
}

import Foundation
import GRPCCore
import MatiaPayProto

// The screens talk to these two protocols, never to gRPC: `Backend` is the real thing,
// tests and the simulator use an in-memory one. Every method throws `APIError` only.

public typealias PaymentEvidence = Matiapay_Client_Merchant_Payments_V1_PaymentEvidence
public typealias EvidenceFrame = Matiapay_Client_Merchant_Payments_V1_Frame
public typealias DepthMapMessage = Matiapay_Common_V1_DepthMap

/// One page of a list, newest first. An empty `nextPageToken` is the last page.
public struct Page<Item: Sendable & Equatable>: Sendable, Equatable {
  public var items: [Item]
  public var nextPageToken: String

  public init(items: [Item], nextPageToken: String = "") {
    self.items = items
    self.nextPageToken = nextPageToken
  }
}

/// The answer to StartPayment: the payment, the sign the payer must show, and until when.
public struct StartedPayment: Sendable, Equatable {
  public var payment: MerchantPayment
  public var gesture: WireGesture
  public var expiresAt: Date

  public init(payment: MerchantPayment, gesture: WireGesture, expiresAt: Date) {
    self.payment = payment
    self.gesture = gesture
    self.expiresAt = expiresAt
  }
}

/// Merchant mode ("Take payments"): matiapay.client.merchant.payments.v1.PaymentService.
public protocol MerchantAPI: Sendable {
  func startPayment(amount: Money) async throws(APIError) -> StartedPayment
  /// Decides the payment: paid, waiting for the payer's phone, or declined. A second call returns the first decision.
  func submitEvidence(paymentID: String, evidence: PaymentEvidence) async throws(APIError) -> MerchantPayment
  func payment(id: String) async throws(APIError) -> MerchantPayment
  func payments(pageToken: String) async throws(APIError) -> Page<MerchantPayment>
  /// Full refund; `.notAllowedNow` unless the payment is paid.
  func refund(paymentID: String) async throws(APIError) -> MerchantPayment
}

/// Customer mode ("Pay with my face"): the enrolment, account, card and payment services.
public protocol CustomerAPI: Sendable {
  func account() async throws(APIError) -> Account
  /// All three purposes at once: the screen only lets the customer go on when each is ticked.
  func giveConsent(textVersion: String) async throws(APIError)
  func submitIDDocument(mrz: String, image: Data) async throws(APIError) -> StepStatus
  func submitSelfie(frames: [Data]) async throws(APIError) -> StepStatus
  /// JCC's order id to open the card form with.
  func startCardLink() async throws(APIError) -> String
  func removeCard() async throws(APIError)
  func deleteFaceData() async throws(APIError)
  func payments(pageToken: String) async throws(APIError) -> Page<CustomerPayment>
  func payment(id: String) async throws(APIError) -> CustomerPayment
  /// The answer to a payment that waits with reason FACE_STEP_UP; `approve: false` rejects it.
  func confirmPayment(id: String, approve: Bool) async throws(APIError) -> CustomerPayment
}

private func call<T>(_ body: () async throws -> T) async throws(APIError) -> T {
  do { return try await body() } catch { throw APIError(error) }
}

extension Backend: MerchantAPI {
  public func startPayment(amount: Money) async throws(APIError) -> StartedPayment {
    try await call {
      let response = try await merchantPayments.startPayment(.with { $0.amount = amount })
      return StartedPayment(payment: response.payment, gesture: response.gesture, expiresAt: response.expiresAt.date)
    }
  }

  public func submitEvidence(paymentID: String, evidence: PaymentEvidence) async throws(APIError) -> MerchantPayment {
    try await call {
      try await merchantPayments.submitPaymentEvidence(
        .with {
          $0.paymentID = paymentID
          $0.evidence = evidence
        },
        options: .slow
      ).payment
    }
  }

  public func payment(id: String) async throws(APIError) -> MerchantPayment {
    try await call { try await merchantPayments.getPayment(.with { $0.paymentID = id }).payment }
  }

  public func payments(pageToken: String) async throws(APIError) -> Page<MerchantPayment> {
    try await call {
      let response = try await merchantPayments.listPayments(.with { $0.pageToken = pageToken })
      return Page(items: response.payments, nextPageToken: response.nextPageToken)
    }
  }

  public func refund(paymentID: String) async throws(APIError) -> MerchantPayment {
    try await call { try await merchantPayments.refundPayment(.with { $0.paymentID = paymentID }, options: .slow).payment }
  }
}

extension Backend: CustomerAPI {
  public func account() async throws(APIError) -> Account {
    try await call { try await account.getAccount(.init()).account }
  }

  public func giveConsent(textVersion: String) async throws(APIError) {
    try await call {
      _ = try await enrolment.giveConsent(.with {
        $0.purposes = [.faceData, .governmentID, .enrolmentPhoto]
        $0.consentTextVersion = textVersion
      })
    }
  }

  public func submitIDDocument(mrz: String, image: Data) async throws(APIError) -> StepStatus {
    try await call {
      try await enrolment.submitIdDocument(
        .with {
          $0.mrz = mrz
          $0.documentImage = image
        },
        options: .slow
      ).status
    }
  }

  public func submitSelfie(frames: [Data]) async throws(APIError) -> StepStatus {
    try await call { try await enrolment.submitSelfie(.with { $0.frames = frames }, options: .slow).status }
  }

  public func startCardLink() async throws(APIError) -> String {
    try await call { try await card.startCardLink(.init(), options: .slow).jccOrderID }
  }

  public func removeCard() async throws(APIError) {
    try await call { _ = try await card.removeCard(.init(), options: .slow) }
  }

  public func deleteFaceData() async throws(APIError) {
    try await call { _ = try await account.deleteFaceData(.init()) }
  }

  public func payments(pageToken: String) async throws(APIError) -> Page<CustomerPayment> {
    try await call {
      let response = try await customerPayments.listPayments(.with { $0.pageToken = pageToken })
      return Page(items: response.payments, nextPageToken: response.nextPageToken)
    }
  }

  public func payment(id: String) async throws(APIError) -> CustomerPayment {
    try await call { try await customerPayments.getPayment(.with { $0.paymentID = id }).payment }
  }

  public func confirmPayment(id: String, approve: Bool) async throws(APIError) -> CustomerPayment {
    try await call {
      try await customerPayments.confirmPayment(
        .with {
          $0.paymentID = id
          $0.approve = approve
        },
        options: .slow
      ).payment
    }
  }
}

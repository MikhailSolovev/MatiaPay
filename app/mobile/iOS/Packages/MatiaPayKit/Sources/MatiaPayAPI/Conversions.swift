import Foundation
import MatiaPayProto
import SwiftProtobuf

// Short names for the generated types the screens use. The generated structs and enums are
// Sendable value types: use them directly as the app's models, no second set of model types.
public typealias Money = Matiapay_Common_V1_Money
public typealias PaymentStatus = Matiapay_Common_V1_PaymentStatus
// "Wire": the gesture as the contract spells it. The app works with CaptureCore.HandGesture.
public typealias WireGesture = Matiapay_Client_Merchant_Payments_V1_Gesture
public typealias DeclineReason = Matiapay_Client_Merchant_Payments_V1_DeclineReason
public typealias MerchantPayment = Matiapay_Client_Merchant_Payments_V1_Payment
public typealias CustomerPayment = Matiapay_Client_Customer_Payments_V1_Payment
public typealias ConfirmationReason = Matiapay_Client_Customer_Payments_V1_ConfirmationReason
public typealias Account = Matiapay_Client_Customer_Account_V1_Account
public typealias StepStatus = Matiapay_Client_Customer_Enrolment_V1_StepStatus
public typealias ConsentPurpose = Matiapay_Client_Customer_Enrolment_V1_ConsentPurpose

extension Matiapay_Common_V1_Money {
  /// Keep amounts as whole minor units (cents) in the app too; convert only to show them.
  public init(minor: Int64, currency: String = "EUR") {
    self.init()
    self.amountMinor = minor
    self.currency = currency
  }

  /// 1250 "EUR" is 12.5.
  // shortcut: two minor digits, right for EUR, the only currency the backend takes; use the ISO 4217 exponent when another one is added.
  public var decimal: Decimal { Decimal(amountMinor) / 100 }

  /// "€12.50" on every phone: the app's texts are English only, so amounts do not follow the phone's region.
  /// Pass a locale to get its own form, e.g. "12,50 €" in de_DE.
  public func formatted(locale: Locale = Locale(identifier: "en_IE")) -> String {
    decimal.formatted(.currency(code: currency).locale(locale))
  }
}

extension Matiapay_Common_V1_PaymentStatus {
  /// False while the app should keep polling GetPayment.
  public var isFinal: Bool {
    switch self {
    case .paid, .declined, .refunded: true
    // UNRECOGNIZED is a value a newer backend added: every switch over a generated enum must handle it.
    case .unspecified, .awaitingEvidence, .awaitingConfirmation, .UNRECOGNIZED: false
    }
  }
}

extension Matiapay_Client_Merchant_Payments_V1_Payment {
  /// nil when the server did not set the field. Reading `createdAt` alone would give 1970.
  public var createdDate: Date? { hasCreatedAt ? createdAt.date : nil }
}

extension Matiapay_Client_Customer_Payments_V1_Payment {
  public var createdDate: Date? { hasCreatedAt ? createdAt.date : nil }
}

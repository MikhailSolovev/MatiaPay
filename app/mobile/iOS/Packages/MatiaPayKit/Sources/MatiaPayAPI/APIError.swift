import GRPCCore

/// What a failed call means for the app. Build it from whatever a generated client method throws:
/// `catch { show(APIError(error)) }`.
public enum APIError: Error, Equatable, Sendable {
  /// UNAUTHENTICATED: no token or an unknown one.
  case unauthenticated
  /// INVALID_ARGUMENT: the request broke a rule of the contract; the text names the field and the rule.
  case invalidRequest(String)
  /// FAILED_PRECONDITION: right request, wrong moment (enrolment step out of order, a card is linked
  /// already, only a paid payment can be refunded).
  case notAllowedNow(String)
  /// NOT_FOUND: no such payment.
  case notFound
  /// UNAVAILABLE: no connection to the server, or the server says "ask again" (card payment in progress).
  case unavailable(String)
  /// DEADLINE_EXCEEDED: no answer within the call's timeout.
  case timedOut
  /// The task that made the call was cancelled. Not a failure to show.
  case cancelled
  /// Everything else: INTERNAL, UNIMPLEMENTED, RESOURCE_EXHAUSTED (message too large), ...
  case server(code: String, message: String)

  public init(_ error: any Error) {
    guard let rpc = error as? RPCError else {
      self = error is CancellationError ? .cancelled : .server(code: "client", message: "\(error)")
      return
    }
    // A call whose task was cancelled throws RPCError(code: .unknown, cause: CancellationError()), not .cancelled.
    if rpc.cause is CancellationError {
      self = .cancelled
      return
    }
    switch rpc.code {
    case .unauthenticated: self = .unauthenticated
    case .invalidArgument: self = .invalidRequest(rpc.message)
    case .failedPrecondition: self = .notAllowedNow(rpc.message)
    case .notFound: self = .notFound
    case .unavailable: self = .unavailable(rpc.message)
    case .deadlineExceeded: self = .timedOut
    case .cancelled: self = .cancelled
    default: self = .server(code: "\(rpc.code)", message: rpc.message)
    }
  }
}

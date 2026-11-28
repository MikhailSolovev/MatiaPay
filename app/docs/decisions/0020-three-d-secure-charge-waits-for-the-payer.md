# 0020: A charge the bank asks 3-D Secure for waits for the payer

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

[Product decision 0011](../../../product/decisions/0011-three-d-secure-in-the-payers-app.md): a payment the payer's bank asks 3-D Secure for waits until the payer passes it in their own app, instead of being declined. The customer contract already had what the app needs: `CONFIRMATION_REASON_THREE_DS` and `Payment.jcc_order_id`, the order JCC's SDK is opened with. The core declined such a charge ([0017](0017-jcc-charge-inline-before-temporal.md)).

## Options considered

1. A timer of our own that declines the payment when the payer is late.
2. Let JCC end the wait: it closes an order nobody paid, and the payment then reads as declined.

## Decision

Option 2: the charge is started, so only JCC knows how it ends ([0017](0017-jcc-charge-inline-before-temporal.md)).

| Where | Change |
|---|---|
| JCC client | `Pay` and `State` return the state of the charge and, when the bank asks for 3-D Secure, JCC's own id of the order: `orderId` of `register.do`, the `mdOrder` attribute of `getOrderStatusExtended.do`. `sessionTimeoutSecs` is 120, not 60: the time the payer has for the bank's check |
| Payment | The new `threeDSOrderId`. The payment moves to `AWAITING_CONFIRMATION` and keeps its charge mark (`chargeStartedAt`) |
| Charge | "The bank asks for 3-D Secure" is no longer an end. Every read of the payment, the till's or the customer's `GetPayment`, asks JCC for the order's status until it is paid or declined |
| Customer API | A payment that waits with `threeDSOrderId` is shown with `CONFIRMATION_REASON_THREE_DS` and `jcc_order_id`. `ConfirmPayment` returns it as it is: its charge is started, so neither answer applies |

## Consequences

- No contract change.
- The merchant's app sees `AWAITING_CONFIRMATION` for both waits, ours and the bank's, and polls `GetPayment` as before.
- JCC is asked on every poll of a payment that waits for the bank's check.
- `ListPayments` still returns payments as stored: a payment JCC closed shows as waiting until somebody reads it with `GetPayment`.
- The longer order lifetime holds for every charge: one we lost track of now ends by itself after 2 minutes, not 1.
- An order in 3-D Secure whose status answer has no `mdOrder` is an `INTERNAL` error for the app that polls.
- **Not checked against JCC's sandbox**, like the charge itself ([0017](0017-jcc-charge-inline-before-temporal.md)): the answer of `paymentOrderBinding.do` with `acsUrl`, status 5 with `mdOrder`, and that JCC's SDK finishes 3-D Secure of such an order by that id are known only from JCC's reference.
- In Temporal ([0010](0010-temporal-with-postgres.md)) the wait becomes a signal with a timeout, and the polling goes.

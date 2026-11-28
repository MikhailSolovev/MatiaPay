# 0017: The JCC charge runs in the handler until Temporal exists

- **Status:** accepted; a payment the bank asks 3-D Secure for is no longer declined, and JCC closes an unpaid order after 120 s, not 60: [0020](0020-three-d-secure-charge-waits-for-the-payer.md)
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

A recognised payer has to be charged, and a paid payment refunded, through JCC ([product decision 0005](../../../product/decisions/0005-jcc-as-acquirer.md), [JCC notes](../../../product/discovery/jcc-gateway-integration.md)). [0010](0010-temporal-with-postgres.md) puts the charge in a Temporal workflow, but Temporal and its PostgreSQL are not set up, and [0015](0015-merchant-rpcs-before-sign-in-and-acquirer.md) left both answers `UNIMPLEMENTED`.

## Options considered

1. Set up Temporal first.
2. Charge in the gRPC handler now, in a way that survives a timeout or a crash, and move it into Temporal later.

## Decision

Option 2. `internal/dependencies/jcc` calls four methods of JCC's REST API with the API account's login and password:

| Step | JCC call | Notes |
|---|---|---|
| Register the order | `register.do` | `orderNumber` = our payment id, so JCC refuses a second order for the same payment; `clientId` = our customer id; `sessionTimeoutSecs=60` |
| Charge the stored card | `paymentOrderBinding.do` | `bindingId` of the customer's card, `tii=F` (the customer starts it) |
| Learn how it went | `getOrderStatusExtended.do` | The answer of the charge call does not say whether money moved: only `orderStatus` does (2 paid, 6 declined, 5 the bank wants 3-D Secure) |
| Refund | `getOrderStatusExtended.do`, then `refund.do` | The whole amount. An order already refunded is left as it is |

**A charge is started once.** Before the first call to JCC the payment gets the customer's id and the time (`customerId`, `chargeStartedAt`). From then on only JCC knows whether money moved, so no later call decides the payment by itself: a repeated `SubmitPaymentEvidence` or a `GetPayment` poll only asks JCC for the order's status and moves the payment to `PAID` or `DECLINED`. Without that mark, a retry after a timeout would decline a charged payment as expired.

- JCC has the order and no final answer: the payment keeps waiting. JCC closes an unpaid order after 60 s, which shows as declined.
- JCC does not know the order: for 2 minutes the first call may still be on its way; after that the payment is declined, because nothing was taken and nothing will be.

The customer's `bindingId` is read from a `cards` collection in MongoDB (`userId`, `bindingId`, `status`), which linking a card in the customer app will fill. We hold JCC's token, never the card number, so we stay in PCI DSS SAQ A.

A payment the bank asks 3-D Secure for was declined ([product decision 0006](../../../product/decisions/0006-decline-when-payer-must-confirm.md)) until it began to wait for the payer: [0020](0020-three-d-secure-charge-waits-for-the-payer.md). Our own step-up was declined too, until it began to wait for the payer's confirmation: [product decision 0007](../../../product/decisions/0007-step-up-waits-for-the-payer.md), [0018](0018-customer-rpcs-before-sign-in-and-s3.md).

## Consequences

- The contract has no "processing" status, so a payment whose charge is under way shows `AWAITING_EVIDENCE` for up to about a minute. [0010](0010-temporal-with-postgres.md) already expects `PAYMENT_STATUS_PROCESSING`.
- JCC's signed callbacks are not used: they need a public HTTPS address. The status call is the only source of truth for now.
- Only euro: `StartPayment` refuses any other currency.
- One JCC account for every merchant. Child merchants (`merchantLogin`) or a payment facilitator set-up are still to be agreed with JCC.
- No SCA exemption is asked for (`externalScaExemptionIndicator`), so banks may ask for 3-D Secure often, and those payments are declined.
- `customer_display_name` is not filled: there is no customer record with a name yet.
- Refunds are whole-amount only, and a refund JCC refuses is an `INTERNAL` error for the app.
- Request signatures are not used. JCC's reference asks for them only in some cases; login and password are enough for these calls.
- Config: `jcc.url`, and `JCC_USERNAME` and `JCC_PASSWORD` from the environment. Locally they live in `app/backend/core/.env`, which git ignores.
- Checked against JCC's sandbox with `task core:sandbox`: the login, registering an order, a second order with the same number, an unknown order, a card JCC does not know, a refund of an unpaid order. With an order paid by hand on JCC's hosted page with a test card: reading it as paid, refunding it, and a second refund that changes nothing.
- **Not checked there: charging a stored card.** Our sandbox account may not store cards: `VERIFY` and `FORCE_CREATE_BINDING` are refused (errors 13 and 14), and a payment with "save card" on comes back with `requestedBindingWasNotCreated`. Until JCC turns stored credentials on, the successful `paymentOrderBinding.do` answer is known only from JCC's reference.
- Moving into Temporal later replaces the mark-and-settle logic with a workflow; the JCC client stays.

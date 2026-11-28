# 0007: A step-up payment waits for the payer's confirmation on their own phone

- **Status:** accepted; a payment the bank asks 3-D Secure for waits too: [0011](0011-three-d-secure-in-the-payers-app.md)
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

[Decision 0006](0006-decline-when-payer-must-confirm.md) declined every payment that needed the payer's own phone, because nothing could take the confirmation. The backend can now: the customer services exist, with `ConfirmPayment`. Our own step-up asks for it in two cases: the face is probably the customer's but not surely, or the amount is over the face-only limit.

## Options considered

1. Keep declining until the customer app is built.
2. Let a step-up payment wait for the payer's answer.

## Decision

Option 2, for our own step-up. The merchant sees the payment waiting; the payer sees it in their app and approves or rejects it.

- Approved: the card is charged, as for a payment by face alone.
- Rejected: declined, and the merchant sees "rejected by the payer".
- No answer within 2 minutes: declined as expired.
- The recognised customer has no card linked: declined at once as "card declined", as before.

## Consequences

- Payments over the face-only limit and borderline matches can now be paid instead of always declined.
- Nothing is charged before the payer's own answer, so a look-alike at the till cannot spend another customer's money: the request goes to the account holder's phone, who rejects it.
- Until the customer app exists, nobody can answer: every step-up payment waits 2 minutes at the till and is then declined, where it was declined at once before.
- No push is sent ([decision 0012](0012-no-push-notifications-in-the-mvp.md)). The payer has to open the app and find the payment.
- An account holder gets confirmation requests for payments a look-alike tries to make. Many of them on one account, or from one merchant, is a signal to watch (merchant fraud controls, [decision 0002](0002-iphone-app-as-mvp-terminal.md)).
- The 2 minutes are a first guess: measure how long payers take.

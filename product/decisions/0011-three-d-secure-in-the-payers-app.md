# 0011: A payment the bank asks 3-D Secure for waits for the payer's own app

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

[Decision 0007](0007-step-up-waits-for-the-payer.md) let our own step-up wait for the payer. A payment the payer's bank asks 3-D Secure for was still declined ([decision 0006](0006-decline-when-payer-must-confirm.md)). We ask for no SCA exemption yet, so banks may ask often ([JCC notes](../discovery/jcc-gateway-integration.md)), and every such payment was lost.

## Options considered

1. Keep declining until the customer app can pass 3-D Secure.
2. Let the payment wait until the payer passes 3-D Secure in their own app.

## Decision

Option 2. The merchant sees the payment waiting, as for a step-up. The payer's app shows it with the reason "3-D Secure" and opens JCC's SDK, where the payer passes their bank's check.

- Passed: the card is charged and the payment is paid.
- Refused or cancelled at the bank: declined as "card declined".
- Not passed within 2 minutes: JCC closes the order, and the payment is declined as "card declined".

Our own approve and reject (`ConfirmPayment`) do nothing here: this check is the bank's. A step-up payment can need both, first our confirmation, then the bank's.

## Consequences

- A payment the bank challenges can be paid instead of always declined.
- Until the customer app exists, nobody can pass the check: such a payment waits 2 minutes at the till and is then declined, where it was declined at once before.
- The payer has to open the app and find the payment: no push is sent ([decision 0012](0012-no-push-notifications-in-the-mvp.md)).
- The merchant cannot tell "the payer ran out of time" from "the bank said no": both are "card declined".
- A step-up payment the bank also challenges can keep the till waiting up to 4 minutes: 2 for our confirmation, 2 for the bank's.
- The 2 minutes are a first guess, as for the step-up: measure how long a bank's check takes.
- Not tried with JCC yet: our sandbox account cannot charge a stored card ([tech 0017](../../app/docs/decisions/0017-jcc-charge-inline-before-temporal.md)).

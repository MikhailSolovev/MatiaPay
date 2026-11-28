# 0006: Decline a payment when the payer would have to confirm on their own phone

- **Status:** superseded by [0007](0007-step-up-waits-for-the-payer.md) for our own step-up and by [0011](0011-three-d-secure-in-the-payers-app.md) for 3-D Secure
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

Two things can ask the payer to confirm a payment on their own phone ([JCC integration](../discovery/jcc-gateway-integration.md)): our own step-up, when the face match is not sure or the amount is over the face-only limit, and the payer's bank, when it asks for 3-D Secure. Both need the customer app, which is not built. The merchant app can already take payments.

## Options considered

1. Decline the payment: the payer pays another way.
2. Leave it waiting for a confirmation nobody can give.
3. Fail the call and leave the payment open.

## Decision

Option 1, until the customer app can confirm a payment. The merchant sees a declined payment at once:

- "not recognised" for our step-up;
- "card declined" when the bank asks for 3-D Secure, and when a recognised customer has no card linked.

## Consequences

- No payment hangs at the till, and nothing is charged without the confirmation it needed.
- More declines than the finished product will have: every amount over the face-only limit, every borderline match, and every payment the bank challenges. With no SCA exemption asked for yet, banks may challenge often.
- The merchant's phone still learns only a coarse reason, never which check failed.
- This goes away when the customer app has payment confirmation and 3-D Secure.

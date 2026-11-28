# 0012: No push notifications in the MVP

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

The designs draw a push from the till's "Confirm on your phone" (m06) to the payer's "Confirm payment" (c08). The backend had a call that stored the phone's push token, and nothing else: nothing sent a push, and nothing read the token.

## Options considered

1. Keep storing the token until pushes are built.
2. Remove it, and build pushes whole when they are needed.

## Decision

Option 2. The payer stands at the till, and the merchant's screen tells them to confirm on their phone. They open the app, which lists the payment that waits for them. The technical side is [tech 0021](../../app/docs/decisions/0021-contracts-and-core-without-the-push-token.md).

## Consequences

- No APNs key, no notification permission to ask for, no token to keep fresh.
- The payer has to open the app and find the payment within 2 minutes ([decision 0007](0007-step-up-waits-for-the-payer.md), [decision 0011](0011-three-d-secure-in-the-payers-app.md)). Measure how many payments time out: that number says when pushes are worth building.
- An account holder whose look-alike tries to pay learns nothing until they open the app. Nothing is charged: the payment expires.
- The designs still draw the push: m06 leads to c08 by the payer opening the app.
- Bringing pushes back is a contract change again, and more than the old call: a token belongs to one phone and to APNs' sandbox or production.

# 0008: No App Attest in the MVP

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

[Decision 0002](0002-iphone-app-as-mvp-terminal.md) put the MVP on the merchant's own iPhone and answered "we don't control the device" with three things: a random gesture drawn by the server, an App Attest assertion on every request, and merchant limits. App Attest proved that a request came from our genuine app on a genuine iPhone. It needed a device registration step in the merchant app and a signature over every evidence request.

The product owner decided to remove it. <!-- TODO product owner: the reason, in a sentence or two. -->

## Options considered

1. Keep App Attest.
2. Remove it from the contracts, the backend and the merchant app.

## Decision

Option 2. A merchant's call is accepted on the merchant's token alone. The technical side is [tech 0019](../../app/docs/decisions/0019-contracts-and-core-without-app-attest.md).

## Consequences

- The merchant app has no device registration and signs nothing: less to build, and no dependency on Apple's attestation service at the till.
- **Nothing proves that evidence comes from our app on a real iPhone.** Whoever holds a merchant's token can send frames, a depth map and a gesture result made by any program. The depth check and the gesture now trust what the sender says, so they stop a photo held to a real phone, not a sender who fabricates the data.
- What is left against a dishonest merchant: the gesture is drawn by the server and expires in 10 seconds, passive liveness runs on the server, a payment over the face-only limit or with a borderline match needs the payer's own phone ([decision 0007](0007-step-up-waits-for-the-payer.md)), and the decision records ([decision 0004](0004-store-payment-evidence.md)). Merchant daily limits and the payout delay are not built yet, and matter more now.
- [Compliance](../compliance/biometric-privacy-and-risk.md): the "merchant-side fraud" risk has lost one of its mitigations. Review it, and the face-only limit, before real money moves.
- JCC and the card schemes may ask how we know a payment request is genuine (business questions in the [JCC notes](../discovery/jcc-gateway-integration.md)).

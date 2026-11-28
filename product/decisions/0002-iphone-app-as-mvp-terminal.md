# 0002: Merchant's iPhone app as the MVP terminal

- **Status:** accepted; App Attest and the nonce are dropped by [0008](0008-no-app-attest-in-the-mvp.md)
- **Date:** 2026-11-27
- **Deciders:** product owner

## Context

SMEs are the target, and hardware cost is a barrier (H2 in [hypotheses](../discovery/hypotheses.md)). Most small merchants already own an iPhone. Its TrueDepth front camera gives a depth map, which is a stronger liveness signal than a cheap RGB camera. See [research](../discovery/face-payment-tech-research.md).

## Options considered

1. Cheap dedicated POS device that we own and lock down.
2. MatiaPay app on the merchant's own iPhone (iPad on a stand works too).

## Decision

Option 2 for the MVP. A dedicated device stays an option for high-volume merchants later.

## Consequences

- Zero hardware cost for the merchant; onboarding is an App Store download.
- We don't control the device, so: the server issues the random gesture, and merchants have daily limits and a payout delay at the start.
- Only iPhones with a TrueDepth camera (Face ID models) are supported. Android is out of MVP scope.
- Face ID is not used: it authenticates the phone owner (the merchant), not the customer.
- Releases go through App Store review; face and depth data must be declared in the privacy details and used only for payment.

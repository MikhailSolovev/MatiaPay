# 0004: Store payment-time evidence for audit

- **Status:** accepted
- **Date:** 2026-11-27
- **Deciders:** product owner

## Context

Without evidence we cannot resolve "that wasn't me" disputes or investigate merchants who replay customers' videos ([decision 0002](0002-iphone-app-as-mvp-terminal.md)). Previously no payment-time frames were stored. See [research, section 3.6](../discovery/face-payment-tech-research.md).

## Options considered

1. Store nothing from the payment.
2. Decision record only.
3. Decision record for every attempt, plus a few frames for approved and step-up payments.

## Decision

Option 3. Decision records go to MongoDB `payment_attempts`; the best face frame and gesture frame go to S3 (`evidence/`, SSE-KMS), deleted by lifecycle after the dispute window.

## Consequences

- Disputes and merchant fraud can be investigated with real evidence.
- More biometric data at rest: consent must cover it, access is restricted to disputes / fraud and logged, frames are never used for matching or training.
- No frames for declined attempts: those people may not be customers and never consented.
- Retention period and whether a user's deletion request may be refused during an open dispute: *confirm* for the launch region.

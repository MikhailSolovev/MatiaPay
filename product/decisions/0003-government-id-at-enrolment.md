# 0003: Collect a government ID at enrolment

- **Status:** accepted; the NFC chip is not read: [0009](0009-id-chip-not-read-in-the-mvp.md)
- **Date:** 2026-11-27
- **Deciders:** product owner

## Context

Face matching at checkout is 1:N, so one person holding two accounts breaks it and opens fraud. A face-only duplicate check misses look-alikes and borderline scores. Payment KYC/AML will most likely require identity verification anyway. See [research](../discovery/face-payment-tech-research.md).

## Options considered

1. Face-only duplicate check.
2. Government ID + face: unique ID per account, selfie matched 1:1 to the ID photo, face duplicate check on top.

## Decision

Option 2. The customer app reads the ID (MRZ / printed fields with Apple Vision). The backend stores an HMAC `idKey` with a unique index in MongoDB, and ID images in S3 next to the selfie.

## Consequences

- One document = one account; one face = one account. Mismatches go to manual review.
- Proves the enrolling person is the document holder, which closes the "enrol my face on a victim's account" risk.
- Longer enrolment: an extra step that can lower completion (H1). Measure it.
- More sensitive data to protect (ID images, ID numbers). Accepted documents and retention depend on the launch region (*confirm*).
- A paid KYC vendor may still be required by the regulator or acquirer; the free reader is for the MVP.

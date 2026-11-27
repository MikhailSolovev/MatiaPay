# Biometric Privacy, Payments Compliance and Risk

Product-side checklist. This is not legal advice: every item marked *confirm* needs sign-off from legal / compliance before launch.

## Launch region(s)

TBD — determines which of the regimes below apply.

## Regulatory checklist

| Area | Question | Owner | Status |
|---|---|---|---|
| Biometric data law (e.g. GDPR special-category data, Illinois BIPA, other local law) | Which apply in our regions, and what do they require? *confirm* | TBD | open |
| Payment authentication (e.g. PSD2 strong customer authentication) | Does a face match count as an authentication factor, and which one? *confirm* | TBD | open |
| Card scheme / PCI DSS | What is our scope if we store or tokenise payment methods? *confirm* | TBD | open |
| Financial licensing (KYC/AML) | Do we need a licence or a licensed partner? *confirm* | TBD | open |

## Consent and data handling

- **Consent:** explicit, separate from terms of service, easy to withdraw. Wording: TBD
- **What we store:** face template in MongoDB **and** the enrolment photo in S3 (private bucket, SSE-KMS), so templates can be re-computed when the model changes ([decision 0001](../decisions/0001-research-models-for-mvp.md)). Raw photos are a bigger liability than templates; whether this is allowed in the launch region is *confirm*. Payment-time evidence ([decision 0004](../decisions/0004-store-payment-evidence.md)): a decision record for every attempt, plus the best face and gesture frames for approved and step-up payments only, in S3 with lifecycle deletion after the dispute window (period *confirm*). Used only for disputes and fraud review. Government ID at enrolment ([decision 0003](../decisions/0003-government-id-at-enrolment.md)): ID images in S3, an HMAC `idKey` for duplicate checks in MongoDB, the plain document number only if KYC requires it, encrypted. Which documents and how long to keep them: *confirm*.
- **Retention and deletion:** TBD; a user can delete their face data at any time — template and S3 photo are deleted together
- **Access and encryption:** TBD
- **Minors / people who cannot consent:** TBD

## Fraud and abuse risks

| Risk | Example | Mitigation | Status |
|---|---|---|---|
| Spoofing | Photo, video or mask presented to the camera | Liveness detection | open |
| Look-alikes / false accepts | Wrong person charged | Match threshold, amount limits, step-up | open |
| Template breach | Stolen face templates cannot be rotated like a password | Encryption, separate storage, breach plan | open |
| Merchant-side fraud | MVP runs on the merchant's own iPhone ([decision 0002](../decisions/0002-iphone-app-as-mvp-terminal.md)); a dishonest merchant replays a customer's video to charge them | Server-issued gesture + nonce, App Attest, TrueDepth depth check, merchant limits and payout delay | open |
| Evidence misuse | Payment-time frames read by staff without a reason, or reused for something else | Access only for the disputes / fraud role, every read logged, lifecycle deletion, no use for matching or training | open |
| Photo breach | Leaked enrolment photos from S3 can be used for spoofing elsewhere | Private bucket, SSE-KMS, access only by the re-embed job and enrolment service, access logging | open |
| Account takeover at enrolment | Attacker enrols their face on a victim's account | Selfie matched 1:1 to the government ID photo, NFC chip check where available, verify payment method | open |
| Duplicate accounts | One person enrols twice (same ID, or two different documents) | Unique `idKey` per document + face duplicate search at enrolment, mismatches to manual review | open |
| Bias | Accuracy differs across demographic groups | Measure per group before launch | open |

## Pre-release gate

A release that changes face capture, matching, storage or payment authorisation needs: this file reviewed, the checklist above current, and legal sign-off recorded in [decisions](../decisions/).

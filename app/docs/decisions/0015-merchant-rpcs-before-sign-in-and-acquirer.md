# 0015: Merchant RPCs before sign-in and the acquirer exist

- **Status:** accepted; the two `UNIMPLEMENTED` rows of the table and the first consequence are superseded by [0017](0017-jcc-charge-inline-before-temporal.md)
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

The merchant services (`DeviceService`, `PaymentService`) are the first RPCs with logic in the core backend ([0003](0003-go-backend-orchestrator.md)). They need things that are not built yet: merchant sign-in is not designed, no customer can enrol, and the card payment through JCC with Temporal ([0010](0010-temporal-with-postgres.md)) does not exist.

## Options considered

1. Wait until sign-in, enrolment and the acquirer exist.
2. Fake the missing parts: an acquirer that approves everything.
3. Build everything that is real today and stop where the missing parts begin.

## Decision

Option 3.

| Part | Now | Replaced by |
|---|---|---|
| Who the merchant is | Static bearer tokens in the config (`merchant.tokens`, token to merchant id), checked for every merchant call before the request is looked at | Merchant sign-in |
| Device check | App Attest verified inside the core against Apple's root CA, committed in `internal/services/appattest/`; the assertion counter is stored per device | — |
| Payment decision | In the handler: expiry, device, gesture, face service (liveness, depth), `$vectorSearch` top 2, thresholds | — |
| A recognised payer (approve or step-up) | `UNIMPLEMENTED`; the payment stays `AWAITING_EVIDENCE` | JCC charge and the payer's confirmation, in Temporal |
| Refund of a paid payment | `UNIMPLEMENTED` | JCC refund |

State is in MongoDB ([0006](0006-stateless-services.md)): `payments`, `payment_attempts` (the decision record of product decision 0004), `merchant_devices`, `device_challenges` (TTL index), and `face_templates`, which is only read.

How these RPCs are tested is its own decision: [0016](0016-how-we-write-tests.md). The card charge and the refund came with [0017](0017-jcc-charge-inline-before-temporal.md).

## Consequences

- No payment can reach `PAID` yet, so nothing claims that money moved.
- The decision thresholds in `config.local.yaml` are placeholders. The real ones come from the prototype (research 3.5).
- Only the best face frame, the one with the depth map, is analysed. No frame is stored: evidence in S3 comes with approved payments. A decision record holds scores and ids, never frames or embeddings.
- Nothing creates the `face_vector` index on `face_templates` outside tests; enrolment will. Without it nobody is recognised.
- A payment whose evidence never arrives stays `AWAITING_EVIDENCE`: there is no timer until Temporal.
- Not built: merchant daily limits and the payout delay (product decision 0002).
- The App Attest check follows Apple's documentation and is tested with a test CA, not yet with an attestation from a real iPhone.
- `task up` now needs `MONGO_URI` in the environment for the core container.

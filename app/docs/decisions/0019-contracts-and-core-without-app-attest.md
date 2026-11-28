# 0019: Contracts and core without App Attest

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

[Product decision 0008](../../../product/decisions/0008-no-app-attest-in-the-mvp.md) takes App Attest out of the MVP. It ran through the contracts and the core: a merchant service to register a device, a signature on every evidence request, a nonce to sign over, and the check inside the core ([0015](0015-merchant-rpcs-before-sign-in-and-acquirer.md)).

## Decision

Everything that existed only for App Attest is removed, not switched off.

| Where | Removed |
|---|---|
| Contracts | The package `matiapay.client.merchant.device.v1` (`DeviceService`). `StartPaymentResponse.nonce`. `SubmitPaymentEvidenceRequest.key_id` and `assertion` |
| Contracts, changed | `SubmitPaymentEvidenceRequest.evidence` is a `PaymentEvidence` message, no longer its bytes: nothing is signed, so the server validates it like any request. Same field number and wire format |
| Core | `internal/services/appattest` with Apple's root CA, the device service and handler, the `devices` and `challenges` repositories, the device check of the payment decision, `keyId` in the decision record, the `app_attest` config, the CBOR dependency |
| Tests | The device registration suite, the test CA that stood for Apple, the four device cases of the evidence suite |

## Consequences

- A merchant call is checked by its bearer token only ([0015](0015-merchant-rpcs-before-sign-in-and-acquirer.md)). What that means for fraud is in the product decision.
- The field numbers of the removed fields are not reserved and the change breaks `task proto:breaking` against `main`: no app is built from the contracts yet.
- The collections `merchant_devices` and `device_challenges` are no longer used. A database that has them keeps them until somebody drops them.
- A payment is still decided once: a second `SubmitPaymentEvidence` returns the first decision, with or without a nonce.
- Bringing App Attest back means new contract fields and a registration step in the merchant app, so it is a contract change again.

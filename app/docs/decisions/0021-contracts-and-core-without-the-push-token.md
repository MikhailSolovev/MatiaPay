# 0021: Contracts and core without the push token

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

[Product decision 0012](../../../product/decisions/0012-no-push-notifications-in-the-mvp.md) takes push notifications out of the MVP. The customer's `DeviceService` had one call, `RegisterPushToken`, which stored the phone's APNs token on the customer ([0018](0018-customer-rpcs-before-sign-in-and-s3.md)). Nothing read it.

## Decision

Everything that existed only for the token is removed.

| Where | Removed |
|---|---|
| Contracts | The package `matiapay.client.customer.device.v1` (`DeviceService`, `RegisterPushToken`) and its generated Go and Swift code |
| Core | The handler, `RegisterPushToken` of the account service, `SetPushToken` of the `customers` repository |
| Tests | The push token suite and the validation case of an empty token. The customer token test calls `GetPayment` instead |

## Consequences

- The change breaks `task proto:breaking` against `main`: no app is built from the contracts yet.
- A customer document that has a `pushToken` keeps it until somebody removes it. Nothing reads it.
- Pushes later need a sender and a new contract: [product decision 0012](../../../product/decisions/0012-no-push-notifications-in-the-mvp.md).

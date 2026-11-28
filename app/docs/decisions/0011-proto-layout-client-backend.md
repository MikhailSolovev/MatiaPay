# 0011: Contracts split into `client/` and `backend/`, one versioned package per area

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

The first contracts had one package per app (`matiapay.merchant.v1`, `matiapay.customer.v1`, `matiapay.face.v1`) with several services each. A breaking change in one area, say device registration, would have meant a new version of the whole app's API. The layout also did not show which contracts leave our infrastructure.

## Options considered

1. One package per app, many services in it.
2. Top-level split by who calls it (`client/` from outside, `backend/` from inside), and one package with one service per area, each versioned on its own.

## Decision

Option 2.

```
app/proto/matiapay/
  client/                    called from outside our infrastructure (the iOS apps)
    merchant/device/v1       DeviceService: App Attest registration
    merchant/payments/v1     PaymentService: checkout, history, refund
    customer/account/v1      AccountService: account state, delete face data
    customer/enrolment/v1    EnrolmentService: consent, ID, selfie
    customer/card/v1         CardService: link and remove the card
    customer/payments/v1     PaymentService: history, confirm on phone
    customer/device/v1       DeviceService: push token
  backend/                   called only inside our infrastructure
    face/v1                  FaceService: face models
  common/v1                  shared types: Money, DepthMap, PaymentStatus
```

Packages follow the path: `matiapay.client.merchant.payments.v1`.

## Consequences

- A breaking change bumps one area to `v2` next to its `v1`; installed apps keep calling `v1` until it is retired. `task proto:breaking` flags such changes.
- Imports pin a version: `customer/account/v1` imports `enrolment/v1` and `card/v1`, and stays on them when those get a `v2`.
- `common/v1` is shared by both sides, so a breaking change there touches everything. Keep it small; a type that must change on one side only moves out of it.
- Swift is generated from `client/` only, so backend contracts never ship inside the apps. Python is generated from `backend/face` only.
- Swift files are named by path (`FileNaming=PathToUnderscores`): the `MatiaPayProto` package is one module and cannot hold two `device.pb.swift` files.
- Remote code generation ([0007](0007-buf-code-generation.md)) allows only 10 `buf generate` requests per hour per IP without a Buf login, and `task proto:gen` makes 3. Every developer runs `buf registry login` once (free account, 960 requests per hour).

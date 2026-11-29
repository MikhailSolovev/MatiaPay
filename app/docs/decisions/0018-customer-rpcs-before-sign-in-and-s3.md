# 0018: Customer RPCs before sign-in and S3 exist

- **Status:** accepted; 3-D Secure in the app is in [0020](0020-three-d-secure-charge-waits-for-the-payer.md), and `DeviceService` with the push token is removed by [0021](0021-contracts-and-core-without-the-push-token.md)
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

The customer services (`EnrolmentService`, `AccountService`, `CardService`, `PaymentService`) answered `UNIMPLEMENTED` since [0013](0013-go-service-layout-and-libraries.md). Without them nobody can enrol, so the merchant RPCs ([0015](0015-merchant-rpcs-before-sign-in-and-acquirer.md), [0017](0017-jcc-charge-inline-before-temporal.md)) recognise nobody. Some of what the customer RPCs need is still missing: customer sign-in is not designed, the core has no S3 access, and nothing sends pushes.

## Options considered

1. Wait for sign-in and S3.
2. Build everything that is real today and stop where the missing parts begin, as [0015](0015-merchant-rpcs-before-sign-in-and-acquirer.md) did for the merchant.

## Decision

Option 2.

| RPC | Now | Not yet |
|---|---|---|
| Who the customer is | Static bearer tokens in the config (`customer.tokens`, token to customer id, a MongoDB ObjectID), checked before the request is looked at | Customer sign-in |
| `GiveConsent` | Stores the purposes, the version of the text and the time | — |
| `SubmitIdDocument` | Reads the machine-readable zone (passport, identity card), checks the check digits of the number and the expiry date, refuses an expired document. Stores `idKey` = HMAC-SHA256(secret, country, type, number) under a unique index ([product decision 0003](../../../product/decisions/0003-government-id-at-enrolment.md)) and the embedding of the largest face on the image. A document of another account is `IN_REVIEW` | The image is not kept. The document's chip is not read: [product decision 0009](../../../product/decisions/0009-id-chip-not-read-in-the-mvp.md) |
| `SubmitSelfie` | Every frame must show one live face. The frame closest to the ID photo must reach `enrolment.min_id_match` and becomes the template in `face_templates`. A face that scores `decision.reject` or more against another customer's template is `IN_REVIEW` | The frames are not kept |
| `GetAccount` | Enrolment steps, the linked card, `face_pay_enabled`. While a card is being linked, each call asks JCC about the order | — |
| `DeleteFaceData` | Deletes the template and the ID photo's embedding; enrolment goes back to before the ID document. `idKey`, consent and name stay | Nothing to delete in S3 yet |
| `StartCardLink` | `register.do` with `amount=0` and `features=VERIFY`, `FORCE_CREATE_BINDING`, `clientId` = customer id; returns JCC's `orderId` for the card form | — |
| `RemoveCard` | `unBindCard.do`, then the card is deleted here. A card JCC stored but we never saw is unlinked too | — |
| `GetPayment`, `ListPayments` | The payments that wait for the customer's confirmation, and those that are, or are being, charged to their card | `merchant_name`: a merchant is only an id in the config |
| `ConfirmPayment` | Approved, the card is charged; rejected, the payment is declined ([product decision 0007](../../../product/decisions/0007-step-up-waits-for-the-payer.md)) | — |

**The card arrives by polling, not by callback.** JCC's signed `bindingCreated` callback needs a public HTTPS address ([0017](0017-jcc-charge-inline-before-temporal.md)). Instead `GetAccount` calls `getOrderStatusExtended.do` for the order of the card form and takes `bindingInfo.bindingId` and `cardAuthInfo.maskedPan` from it. One card per customer: a unique index on `cards.userId`.

**A step-up payment waits for the payer.** When the face is probably the customer's but not surely, or the amount is over the face-only limit, the till's `SubmitPaymentEvidence` no longer declines: the payment goes to `AWAITING_CONFIRMATION` with the customer's id and `confirmBy`, two minutes ahead, and nothing is charged. `ConfirmPayment` then starts the same charge as the till does, with the same started-once mark ([0017](0017-jcc-charge-inline-before-temporal.md)): the code moved to `internal/services/charge`, which both apps' services call. There is no timer until Temporal, so an unanswered payment is declined as expired by the next read of it: the till's `GetPayment` poll, or the customer's `GetPayment` or `ConfirmPayment`. The first answer stays: a second `ConfirmPayment` returns the payment as it is.

**The service makes the vector index.** At start it creates `face_vector` on `face_templates` when it is missing and waits until MongoDB can search it: a search fails while the index is being built. The start timeout is 2 minutes for that.

State is in MongoDB ([0006](0006-stateless-services.md)): the new `customers` collection (consent, steps, `idKey`, name, the ID photo's embedding), `face_templates` and `cards`, which are now written.

## Consequences

- A customer can enrol, link a card and be recognised and charged at the till, and confirm a larger payment on their phone. `test/cases/customer/enrol_and_pay_test.go` and `confirm_payment_test.go` go the whole way.
- The payer learns of a waiting payment only when their app lists payments: there is no push. A waiting payment nobody reads stays in the customer's list as waiting until somebody does.
- **No image is stored**, neither the ID nor the selfie, although product decision 0003 and [0005](0005-cloud-mongo-and-s3.md) put them in S3. Less sensitive data at rest, but no re-embedding on a model switch and no ID image for KYC until the core has S3. The ID photo's embedding on the customer is biometric data: `DeleteFaceData` removes it.
- **A document is trusted on its zone and photo alone** ([product decision 0009](../../../product/decisions/0009-id-chip-not-read-in-the-mvp.md)): a forged or altered document passes if its check digits are right.
- `IN_REVIEW` has no reviewer: nothing takes a customer out of it yet.
- `enrolment.min_id_match` is a placeholder like the thresholds of 0015. The liveness and duplicate checks reuse `decision.min_liveness` and `decision.reject`.
- `ENROLMENT_ID_KEY_SECRET` is a new required secret, 32 characters or more, from the environment (KMS later). Changing it lets every document open a second account.
- Document numbers longer than 9 characters (some identity cards) are refused.
- Linking a card cannot be tried in JCC's sandbox: `register.do` with `VERIFY` answers error 13 until JCC turns stored credentials on. `task core:sandbox` shows that, and checks reading an order without a card and unlinking an unknown card. Which `orderStatus` a verify-only order ends in is not documented; the code looks only at `bindingInfo`.
- A rejected ID or selfie leaves only a log line with the reason, not a decision record like `payment_attempts`.
- `customer_display_name` of the merchant's payment was empty at first, though customers had a name. Since 2026-11-29 it is the customer's name from the moment the charge starts, copied to the payment: a payment that still waits for the payer's confirmation shows no name, because the face alone was not sure enough.
- The first start on a new database takes as long as MongoDB needs to build the vector index.

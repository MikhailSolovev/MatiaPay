# JCC Payment Gateway: What MatiaPay Uses

Research date: 2026-11-27, from the [JCC developer docs](https://gateway.jcc.com.cy/developer/#ecommerce). Acquirer choice: [decision 0005](../decisions/0005-jcc-as-acquirer.md).

## How face payment maps onto JCC

JCC is an **e-commerce (card-not-present) gateway**, so a MatiaPay payment is a **stored-credential payment**:

1. **Enrolment:** the customer links a card once. JCC stores it and gives us a token, the `bindingId`, tied to our user id (`clientId`). We never see the card number.
2. **At the till:** after the face match picks the user, the backend charges that user's `bindingId` as a **customer-initiated transaction** (`tii=F`, "unscheduled CIT"): the customer is present and starts the payment by showing their face and the gesture.

## API calls we use

Base URLs: test `https://gateway-test.jcc.com.cy/payment/rest/`, prod `https://gateway.jcc.com.cy/payment/rest/`.

| Call | When | Key parameters |
|---|---|---|
| `register.do` + `features=VERIFY` + `FORCE_CREATE_BINDING` | Enrolment: link a card with no charge | `amount=0`, `clientId` = our user id, `returnUrl`. Card is typed into JCC's own form, with 3-D Secure |
| **Mobile SDK Payment** (iOS) | Card entry UI in the customer app | JCC-hosted card form with built-in 3DS, so card data never touches our app or servers |
| `getBindings.do` / binding callback | Enrolment: get the `bindingId` | Signed callback `operation=bindingCreated` is the main path |
| `register.do` | Every payment: create the order | `orderNumber` = our payment attempt id (unique, so a retry can't create a second order), `amount` in cents, `currency=978` (EUR), `clientId`, `merchantLogin` (the SME), `dynamicCallbackUrl` |
| `paymentOrderBinding.do` | Every payment: charge the stored card | `mdOrder` from `register.do`, `bindingId`, `tii=F`, optional `externalScaExemptionIndicator=LVP/TRA` |
| `getOrderStatusExtended.do` | After a payment, and on any timeout | `orderStatus`, `actionCode`, `paymentAmountInfo.paymentState` |
| Signed callback notifications | Source of truth for payment events | Asymmetric checksum: deposited, declined, reversed, refunded, binding created/disabled |
| `reverse.do` | Cancel a payment the same day | `orderId`, `merchantLogin` |
| `refund.do` | Refund after settlement (full or partial) | `orderId`, `amount`, `merchantLogin` |
| `unBindCard.do` | Customer removes a card or deletes the account | `bindingId` |

**Security:** a dedicated API account (`-api` login) or token. JCC may also ask for **RSA request signatures** (headers carry a SHA-256 hash and signature of the body); its reference says this is usually required only for P2P, AFT and OCT calls, and the sandbox accepts ours without them. JCC's callbacks are verified with JCC's public key.

**PCI DSS:** with Mobile SDK Payment / redirect we only fill in **SAQ A**, the lightest level. Never use `createBindingNoPayment.do` or `instantPayment.do` with raw card numbers: that puts us in **SAQ D** plus quarterly scans.

### Not needed for the MVP

Pay by Link, permanent links / Universal QR, CMS plugins, Payment Widget, MOTO, installments, DCC, Antamivi loyalty, two-phase (`registerPreAuth.do` / `deposit.do`, only useful if the final amount changes after the face check, e.g. tips). Apple Pay / Google Pay could later be a second way to link a card.

## Enrolment: linking a card

```mermaid
sequenceDiagram
    actor U as Customer
    participant App as Customer app
    participant SDK as JCC Mobile SDK Payment
    participant API as MatiaPay backend
    participant JCC as JCC gateway

    Note over U,API: ID and face enrolment already done
    App->>API: Link card
    API->>JCC: register.do (amount 0, VERIFY, FORCE_CREATE_BINDING, clientId = userId)
    JCC-->>API: orderId
    API-->>App: orderId
    App->>SDK: Open card form
    U->>SDK: Enter card, pass 3-D Secure with the bank
    SDK->>JCC: Card data (never through MatiaPay)
    JCC-->>API: Signed callback bindingCreated (clientId, bindingId)
    API->>API: Save bindingId on the user, mark payment method active
    API-->>App: Card linked, face pay enabled
```

## Payment at the till

```mermaid
sequenceDiagram
    actor P as Payer
    participant T as Merchant iPhone app
    participant API as MatiaPay backend
    participant CApp as Payer's MatiaPay app
    participant JCC as JCC gateway

    T->>API: Face + gesture evidence, amount
    API->>API: Liveness, 1:N match, decision = approve
    API->>JCC: register.do (orderNumber = attemptId, amount, clientId, merchantLogin = SME)
    JCC-->>API: mdOrder
    API->>JCC: paymentOrderBinding.do (mdOrder, bindingId, tii = F, SCA exemption if allowed)
    alt Approved without 3DS
        JCC-->>API: Success
        API-->>T: Paid ✓
    else Issuer asks for 3-D Secure
        JCC-->>API: acsUrl
        CApp->>API: Payer opens the app: 12.50 at the shop waits for the bank's check
        P->>CApp: Approve in the bank challenge
        CApp->>JCC: Complete 3DS
        JCC-->>API: Signed callback deposited
        API-->>T: Paid ✓
    else Declined
        JCC-->>API: Decline + actionCode
        API-->>T: Declined, pay another way
    end
    JCC-->>API: Signed callback (final status)
    API->>JCC: getOrderStatusExtended.do on timeout, never retry blindly
```

The same own-phone path implements our own **step-up** (borderline face match or amount above the face-only limit), so the payer never types a PIN on the merchant's phone.

## Avoiding 3-D Secure challenges

Under PSD2 (EU, so JCC/Cyprus) we **cannot remove 3DS challenges completely**: the customer's bank (issuer) always has the last word. The goal is that most everyday payments go through without one, and the rest are approved in the payer's own app.

What we can do, best first:

| Lever | How | Limit |
|---|---|---|
| **Low-value exemption** (`externalScaExemptionIndicator=LVP`) | Payments ≤ €30 skip SCA | The bank counts: after 5 payments or €100 in total since the last SCA, it challenges. So roughly every 5th small payment gets a challenge |
| **Transaction risk analysis** (`TRA`) | JCC's fraud check vouches for the payment | Up to €100 / €250 / €500 only if the acquirer's fraud rate is below 0.13% / 0.06% / 0.01%. JCC must agree to apply it |
| **Exemptions, not "no 3DS"** | Ask for the exemption and let the bank decide. If it refuses (soft decline), fall back to the challenge in the payer's app | Exempted payments have no liability shift: fraud chargebacks are ours / the merchant's. The [audit evidence](face-payment-tech-research.md) (section 3.6) is our defence |
| **Challenge in the payer's own app** | Already in the payment flow above | One tap in the bank app, not on the merchant's phone |

What we **must not** do: send customer-started payments as merchant-initiated (`tii=U`) or MOTO to stay out of SCA. That breaks card-scheme rules and can cost us the JCC account.

Ways to get to (almost) zero challenges, both bigger projects for later:

- **Prepaid MatiaPay balance.** The customer tops up, say €50, with one 3DS, and face payments draw down the balance without a card payment each time. Needs an e-money licence or a licensed partner, and the MatiaPay app then has to apply SCA itself.
- **Delegated authentication** with Visa / Mastercard: banks let MatiaPay perform SCA. Needs scheme approval and two factors. The face is one factor; a random gesture is not a second one, so it would need e.g. a PIN.

Outside the EU (e.g. a non-EU launch) SCA is not mandatory and 3DS can simply be skipped, at the price of fraud liability.

## What we must ask JCC for

These are merchant-level permissions or settings, not self-service:

**Sandbox, checked 2026-11-28:** our test account has none of item 1 yet. `register.do` refuses `VERIFY` ("Merchant doesn't have the permission to verify payments") and `FORCE_CREATE_BINDING`, and paying on the hosted page with "Save card" on stores no card. A plain card payment and its refund work. So face payment cannot be tried end to end in the sandbox until JCC turns stored credentials on.

1. **Stored credentials**, plus `VERIFY` and `FORCE_CREATE_BINDING` (link a card with no charge).
2. **Payments without CVC** ("Can process payments without confirmation of CVC"). Without it `paymentOrderBinding.do` needs the CVC on every payment, which breaks face pay.
3. **SCA exemptions** (`externalScaExemptionIndicator`: LVP low-value, TRA risk analysis). Without them most issuers ask for 3DS on every payment.
4. **Multi-merchant set-up:** each SME as a **child merchant** (`merchantLogin`) or MatiaPay as a **payment facilitator** (`paymentFacilitator` block). This decides who is the merchant of record, who onboards and checks the SMEs (KYB), and who settles to them.
5. **Signed callbacks** (asymmetric), with `clientId` and `bindingId` included.
6. **Request signature** certificate upload.
7. **Mobile SDK Payment** for iOS.

### Business questions

- **Scheme rules:** is an in-store payment started by face and charged as a card-not-present stored-credential CIT acceptable to Visa and Mastercard, and under which MCC?
- **Fees:** JCC's rate for these transactions. Card-not-present can cost more than card-present.
- **Chargebacks:** payments without 3DS put fraud chargebacks on the merchant (or us). Our [audit evidence](face-payment-tech-research.md) (section 3.6) is the defence.
- **PSD2:** JCC is in Cyprus, so the EU rules apply. Is a face match plus gesture acceptable as part of SCA, or only 3DS by the issuer? Today the answer is likely "only 3DS, unless an exemption applies".

# 0005: JCC as the acquirer / payment gateway

- **Status:** accepted
- **Date:** 2026-11-27
- **Deciders:** product owner

## Context

Face payments need an acquirer to move money from the customer's card to the merchant. See [JCC integration](../discovery/jcc-gateway-integration.md).

## Options considered

1. JCC Payment Gateway (Cyprus).
2. Another acquirer / PSP.

## Decision

JCC. Each payment is a stored-credential, customer-initiated card payment (`register.do` + `paymentOrderBinding.do`, `tii=F`). Cards are linked once at enrolment through JCC's Mobile SDK Payment with 3-D Secure.

## Consequences

- No card data at MatiaPay: PCI DSS SAQ A.
- Payments run over card schemes, so the "lower fees than card networks" line in the [vision](../vision/product-vision.md) needs revisiting once JCC quotes its rate.
- EU rules (GDPR, PSD2 strong customer authentication) apply if we launch in Cyprus. Issuers may ask for 3DS, so the payer's own MatiaPay app must handle 3DS challenges.
- Depends on JCC enabling: stored credentials, payments without CVC, SCA exemptions, and a child-merchant or payment-facilitator set-up for SMEs.

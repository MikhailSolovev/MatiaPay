# 0026: A stand-in for JCC's gateway in local runs with a phone

- **Status:** accepted
- **Date:** 2026-11-29
- **Deciders:** product owner

## Context

The app is tested by hand on a real iPhone against the local backend ([0025](0025-a-phone-reaches-the-local-core.md)). JCC's sandbox does not let our account store cards ([0018](0018-customer-rpcs-before-sign-in-and-s3.md)): `register.do` with `VERIFY` answers error 13. So no customer could link a card, face pay never switched on, and a recognised payer was declined for the missing card. No run could end as paid, and the screens after the card were out of reach.

## Options considered

1. Wait until JCC turns stored cards on for the sandbox account.
2. A fake acquirer inside the core, switched on by a setting.
3. A stand-in for the gateway as its own small service; the core is pointed at it.

## Decision

Option 3. `app/backend/jccstandin` is a small Go service (standard library only) that answers the five calls the core's JCC client makes (`register.do`, `paymentOrderBinding.do`, `getOrderStatusExtended.do`, `refund.do`, `unBindCard.do`) and serves the one page a customer sees: the card form. The bank's 3-D Secure check has no page: it is one call, `POST /payment/standin/bank`, which the customer app makes when the payer confirms. The core is unchanged: `docker-compose.phone.yml` sets its `JCC_URL` to the stand-in, and `task up:phone` starts both. `task up` and `task core:run` still talk to JCC's sandbox.

The card form offers three test cards, and the card picks how its charges go, as the test cards of a real sandbox do. So every path of the apps can be played:

| Test card | A charge of it |
|---|---|
| Card that pays, `411111**1111` | Paid |
| Card the bank declines, `400000**0002` | Declined |
| Card with 3-D Secure, `555555**4444` | The bank asks for 3-D Secure: the payment waits until the payer taps "Confirm payment" on c08 in their app, or 2 minutes pass |

A customer has one card at a time: to try another, they remove the card in the app and link the next. The kind of the card is part of its token, so the stand-in keeps no list of cards.

The core's own rules stay in front of it: over the face-only limit of `config.local.yaml` the payer first confirms in their app ([product decision 0007](../../../product/decisions/0007-step-up-waits-for-the-payer.md)).

In the app, JCC's SDK cannot be used here: it only talks to a real gateway. With `MATIAPAY_JCC_STAND_IN = YES` in `Local.xcconfig` a Debug build uses `JCCStandIn`, behind the same `JCCScreens` protocol. Its card form is the stand-in's page in the web view the app already has for the real gateway's 3-D Secure page. Its 3-D Secure check is a simple confirm: the payer taps "Confirm payment" on c08 and the app tells the stand-in, with no bank screen in between. A release build never has the stand-in.

## Consequences

- A local run can go from enrolment to a paid, a declined, a waiting and a refunded payment. No real card and no money is involved.
- What the stand-in proves is our side: the core's calls, the states, the apps' screens. It proves nothing about JCC. Its behaviour is our reading of JCC's reference and of what the sandbox showed; where the real gateway differs, only JCC can tell.
- The core's own check of its JCC client, `TestSandbox`, passes against the stand-in (`JCC_URL=http://127.0.0.1:8081/payment/rest` with `task jcc:run`). That test compared a charge with its state and no longer compiled against the client of [0020](0020-three-d-secure-charge-waits-for-the-payer.md); it is fixed.
- JCC's SDK and its card form are still untested, and stay so until the sandbox stores cards.
- The real bank page of 3-D Secure, the gateway's `acsRedirect.do` in the app's web view, is not exercised by the stand-in: there the check is one tap.
- Orders live in the stand-in's memory: a restart forgets them. A stored card survives a restart, because any token the stand-in made is accepted until it is unlinked.
- The stand-in has no login and listens on the local network while `task up:phone` runs. It holds no card data.
- `Info.plist` allows plain HTTP to local addresses (`NSAllowsLocalNetworking`), which the stand-in's pages need.

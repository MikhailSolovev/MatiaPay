# MatiaPay iOS app

One app for both sides ([product decision 0010](../../../product/decisions/0010-one-app-shake-to-choose-mode.md)): **Pay with my face** (customer screens, `c`) and **Take payments** (merchant screens, `m`). A shake opens the mode chooser (`s01`). Why it is built this way: [tech 0022](../../docs/decisions/0022-ios-app-structure-and-libraries.md). The screens: [design/README.md](../../../design/README.md).

SwiftUI, Swift 6, iOS 26.0 or later, iPhone only, portrait only.

## Layout

```
app/mobile/iOS/
├── MatiaPay.xcodeproj        open this in Xcode
├── Config/                   build settings (*.xcconfig) and Info.plist
├── Packages/MatiaPayKit/     everything that is not a screen; its tests run on the Mac
│   ├── MatiaPayAPI           the gRPC connection and the two protocols screens use (MerchantAPI, CustomerAPI)
│   ├── CaptureCore           pure logic: gestures, frame choice, machine-readable zone, depth maps
│   ├── CaptureKit            camera, Vision, the camera screen, the replay camera
│   └── CaptureFixtures       drawn hands and depth maps for tests and the simulator
├── MatiaPay/                 the app
│   ├── App/                  start-up, the two modes, shake, the mode chooser (s01)
│   ├── DesignSystem/         colours, text styles, buttons, glass, cards (design/brand/README.md)
│   ├── Features/Enrolment/   c01, c02, c03, c05, c06, c07
│   ├── Features/Checkout/    m01-m07
│   ├── Features/CustomerHome/      c08, c09, c10
│   ├── Features/MerchantBusiness/  m08, m09
│   ├── JCC/                  JCC's card form and 3-D Secure page
│   ├── Demo/                 Debug only: in-memory backend, scripted camera, fake JCC screens
│   └── Resources/            fonts, asset catalog
├── MatiaPayTests/            unit tests (Swift Testing)
└── MatiaPayUITests/          one or more UI tests per screen (XCUITest)
```

Rules for adding files:

- **Never edit `project.pbxproj` by hand and do not change build settings in Xcode's UI.** The three folders `MatiaPay/`, `MatiaPayTests/` and `MatiaPayUITests/` are synchronized: a file dropped into them is part of the target. Settings live in `Config/*.xcconfig`.
- Every `.swift` file name is unique inside its target; every resource file name is unique inside `MatiaPay/`.
- Only source code and resources go into the three folders: everything in `MatiaPay/` is shipped inside the app.
- No file named `Info.plist` in those folders (it lives in `Config/`).

## Running

Open `MatiaPay.xcodeproj`, pick an iPhone simulator, Run.

- **Simulator and tests** run on the demo set in `MatiaPay/Demo/`: an in-memory backend shared by both modes, a scripted camera (the simulator has no camera) and fake JCC screens. A payment taken in merchant mode shows up in customer mode. Shake with Device > Shake.
- **A real iPhone** talks to the real backend and uses the real camera: see below.

### On a real iPhone, against the backend on this Mac

Nothing is deployed ([tech 0024](../../docs/decisions/0024-everything-runs-locally.md)), so the phone talks to the core on the Mac over the local network ([tech 0025](../../docs/decisions/0025-a-phone-reaches-the-local-core.md)).

Once:

1. On the iPhone: Settings > Privacy & Security > Developer Mode, on, restart. It needs iOS 26 or later and a Face ID camera.
2. In Xcode: Settings > Accounts, your Apple ID. A free Personal Team is enough.
3. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` (git-ignored) and fill it:
   - `DEVELOPMENT_TEAM`: your team id.
   - `MATIAPAY_API_HOST`: this Mac's local name, `<name>.local` (`scutil --get LocalHostName`), or its address on the Wi-Fi.
   - `MATIAPAY_API_PORT = 8080`, `MATIAPAY_API_TLS = NO`.
   - The two tokens of `app/backend/core/config/config.local.yaml`.
   - `MATIAPAY_JCC_GATEWAY = http://<this Mac>:8081/payment` (written `http:/$()/...` in an xcconfig) and `MATIAPAY_JCC_STAND_IN = YES`: the JCC stand-in ([tech 0026](../../docs/decisions/0026-jcc-stand-in-for-local-runs.md)).

Every time:

1. `task up:phone` at the repo root: the core, the face service, MongoDB and the JCC stand-in in Docker, the core and the stand-in open to the local network. `docker compose logs -f core jcc` shows the calls.
2. The phone on the same Wi-Fi as the Mac, connected by cable the first time.
3. In Xcode pick the iPhone, Run. The first time, trust the developer on the phone: Settings > General > VPN & Device Management.
4. The first call asks for the local network: allow it.
5. `task down` when done. It drops the local data: the next run starts with nobody enrolled.

To look at the data of a run, connect a MongoDB client to `mongodb://127.0.0.1:27019/?directConnection=true`, database `matiapay` (this Mac only).

A run goes all the way: consent, a real ID scan, the selfie, the stand-in's card form, then the till with the gesture and the face match. Customer and merchant are the two modes of the same phone: shake to switch. The card picked on the stand-in's form decides how a payment ends:

| Test card | Ending at the till |
|---|---|
| Card that pays, `411111**1111` | Paid (m05) |
| Card the bank declines, `400000**0002` | Card declined (m07) |
| Card with 3-D Secure, `555555**4444` | The till waits (m06); the payer opens customer mode and taps "Confirm payment" (c08) |

To try another card: customer mode, the "…" menu, Remove card, then Add card again. Whatever the card, an amount over €50 first asks the payer to confirm in customer mode (c08): that is our own step-up. No real card and no money is involved.

Launch arguments (Debug builds):

| Argument | Effect |
|---|---|
| `-uiTest YES` | Use the demo set on a phone too |
| `-appMode customer` / `merchant` | Start in that mode |
| `-uiTestScenario <names>` | Demo states, joined with `,`: `enrolled`, `backendDown`, and each feature's own (`*Scenarios.swift`), e.g. `checkout.declined` |

## Tests

| What | Where | Run |
|---|---|---|
| gRPC layer, gesture rules, MRZ reading, frame choice, depth maps | `Packages/MatiaPayKit/Tests` | `task ios:kit:test` (on the Mac, no simulator) |
| The model of every screen, the demo backend | `MatiaPayTests/` | `task ios:test` |
| Every screen through the real UI, with a screenshot attached per screen | `MatiaPayUITests/` | `task ios:test` |

`task ios:test` needs an iOS simulator runtime (Xcode > Settings > Components).

## Configuration

`Config/Base.xcconfig` holds the defaults; `Config/Local.xcconfig` overrides them on your machine and is never committed. The values reach the app through `Config/Info.plist` and `AppConfig`.

| Setting | Default | Meaning |
|---|---|---|
| `MATIAPAY_API_HOST`, `MATIAPAY_API_PORT`, `MATIAPAY_API_TLS` | `localhost`, `8080`, `NO` | The core backend |
| `MATIAPAY_MERCHANT_TOKEN`, `MATIAPAY_CUSTOMER_TOKEN` | empty | The static bearer tokens of the backend config (tech 0015, 0018). They can be read out of the built app |
| `MATIAPAY_JCC_GATEWAY` | JCC's test gateway | The card form and 3-D Secure |
| `PRODUCT_BUNDLE_IDENTIFIER` | `com.matiapay.app` | Change it in `Local.xcconfig` if your team cannot have this one |
| `DEVELOPMENT_TEAM` | empty | Your own team id, in `Local.xcconfig` only |

## Known gaps

- **Only a real iPhone with a TrueDepth camera can check** the camera screens (c03, c05, m03): reading a real document, the head turn, the gesture rules on a real hand, the depth map.
- **JCC's own card form (its SDK) is untested**: JCC's sandbox does not store cards for our account (tech 0018). Local runs use the stand-in's form instead (tech 0026).
- **With the real gateway the card form leaves a blank sheet** after the bank's check until the backend registers the card order with `returnUrl=sdk://done`; the customer closes it and the card is still found.
- **The shop's name** is not in the contract or the config, so the screens that draw "Café Lemon" leave it out. The customer's lists show "Payment" where the merchant name would be: the backend sends none yet.
- **Gesture pictures**: only the V sign is drawn in the designs; thumb up, open palm and pointing up use system symbols.

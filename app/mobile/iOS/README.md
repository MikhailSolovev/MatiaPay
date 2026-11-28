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
- **A real iPhone** talks to the real backend and uses the real camera. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` (git-ignored) and set your team id, the backend address and the two tokens. A phone cannot reach `localhost`: use the Mac's address on the local network or the deployed host.

Launch arguments (Debug builds):

| Argument | Effect |
|---|---|
| `-uiTest YES` | Use the demo set on a phone too |
| `-appMode customer` / `merchant` | Start in that mode |
| `-uiTestScenario <names>` | Demo states, joined with `,`: `enrolled`, `backendDown`, and each feature's own (`*Scenarios.swift`), e.g. `checkout.declined` |
| `-uiTestShakeButton YES` | An invisible button `debug.shake` that does what a shake does |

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
| `PRODUCT_BUNDLE_IDENTIFIER` | `com.matiapay.app` | Cannot change after the first upload |
| `DEVELOPMENT_TEAM` | empty | Your own team id, in `Local.xcconfig` only |

## Before the first TestFlight build

- [ ] An Apple Developer team of our own, its id in `Config/Local.xcconfig`, the bundle id registered to it, and an app record in App Store Connect.
- [ ] A backend the testers' phones can reach, with TLS: set the host, port, `MATIAPAY_API_TLS = YES` and the tokens for the Release build. Every tester shares the one customer account behind the customer token until sign-in exists.
- [ ] The real app icon: replace `MatiaPay/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` (1024 x 1024, no alpha channel). Today it is a flat placeholder.
- [ ] Raise `CURRENT_PROJECT_VERSION` for every upload.
- [ ] Fill `NSPrivacyCollectedDataTypes` in `MatiaPay/PrivacyInfo.xcprivacy` and the App Privacy answers in App Store Connect: face data, ID photo, name, payments ([compliance](../../../product/compliance/biometric-privacy-and-risk.md)).
- [ ] Approve the camera permission text (`NSCameraUsageDescription` in `Config/Info.plist`) and the consent texts of c02.
- [ ] A privacy policy address (needed for external testers).
- [ ] Archive: destination "Any iOS Device", Product > Archive, then Distribute App > TestFlight.

No capability is needed: there are no push notifications ([product decision 0012](../../../product/decisions/0012-no-push-notifications-in-the-mvp.md)).

## Known gaps

- **Only a real iPhone with a TrueDepth camera can check** the camera screens (c03, c05, m03): reading a real document, the head turn, the gesture rules on a real hand, the depth map.
- **Card linking cannot be tried against JCC's sandbox**: `StartCardLink` fails there until JCC turns stored cards on (tech 0018). c06 shows its error state.
- **The card form leaves a blank sheet** after the bank's check until the backend registers the card order with `returnUrl=sdk://done`; the customer closes it and the card is still found.
- **The shop's name** is not in the contract or the config, so the screens that draw "Café Lemon" leave it out. The customer's lists show "Payment" where the merchant name would be: the backend sends none yet.
- **Gesture pictures**: only the V sign is drawn in the designs; thumb up, open palm and pointing up use system symbols.

# 0022: iOS app: one SwiftUI app, a local package for gRPC and capture, Apple Vision for gestures

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

The iOS app is one app with a customer mode and a merchant mode ([product decision 0010](../../../product/decisions/0010-one-app-shake-to-choose-mode.md)). It talks gRPC to the core ([0002](0002-grpc-and-proto-contracts.md)) with the Swift code generated in `app/proto` ([0009](0009-generated-code-in-proto.md)). The research picked MediaPipe for the gesture check on the phone ([product decision 0001](../../../product/decisions/0001-research-models-for-mvp.md)). The simulator has no camera, and the backend is rarely running next to it.

## Options considered

1. Gestures: MediaPipe's gesture recognizer, or Apple's Vision hand pose with our own rules.
2. Project: a generated project (Tuist, XcodeGen), or a plain committed `.xcodeproj`.
3. Code that is not a screen: inside the app target, or in a local Swift package.

## Decision

| Part | Choice | Why |
|---|---|---|
| Gestures | Apple Vision hand pose and a rule-based classifier for the four signs, in `CaptureCore` | MediaPipe for iOS ships through CocoaPods as a binary and a model bundle. Vision is in the system, and the rules are plain functions with tests. The capture sits behind `CaptureService`, so MediaPipe can replace it |
| ID document | Apple Vision text recognition and our own reader of the machine-readable zone, check digits included | Same reason; it matches what the core's parser accepts |
| UI | SwiftUI, one `@MainActor @Observable` model per feature, iOS 26.0 minimum | The designs are iOS 26 Liquid Glass; grpc-swift 2 needs iOS 18 anyway |
| Project | A committed `MatiaPay.xcodeproj` with file-system-synchronized folders | Opens in Xcode with no tool; adding a file needs no project edit |
| Not-a-screen code | The local package `Packages/MatiaPayKit`: `MatiaPayAPI`, `CaptureCore`, `CaptureKit`, `CaptureFixtures` | Its tests run on the Mac with `swift test`, without a simulator |
| Backend access | Screens use the protocols `MerchantAPI` and `CustomerAPI`; `Backend` implements them over one HTTP/2 connection (grpc-swift-nio-transport, Network.framework) | Screens and their tests never see gRPC. The generated messages are the models: no second set of types |
| Simulator and tests | Debug builds carry a demo set: an in-memory backend for both modes, a scripted camera, fake JCC screens. The simulator and every test use it | The simulator has no camera; UI tests must not depend on a running backend |
| Card form, 3-D Secure | JCC's own SDK (`github.com/Radarpayments/ios-sdk`, MIT, built from source) behind the protocol `JCCScreens`; 3-D Secure of a payment is the gateway's page in a web view | The card never passes through us ([product decision 0005](../../../product/decisions/0005-jcc-as-acquirer.md)) |
| Settings | `Config/*.xcconfig` to `Info.plist` to `AppConfig`; the team id and the tokens only in the git-ignored `Local.xcconfig` | Nothing personal or secret in git |
| Tests | Swift Testing for models and logic; XCUITest for every screen on the demo set, with a screenshot attached | |

## Consequences

- Three packages come with it: grpc-swift-nio-transport, MatiaPayProto (local) and JCC's SDK. No CocoaPods.
- The gesture rules are ours to tune: they were tested on drawn hands, never on a real one. The core checks that the gesture is the one it asked for and only stores the classifier's score.
- The demo backend copies the core's behaviour by hand. It can drift; the gRPC layer itself is tested against an in-process server in the package.
- Static bearer tokens are compiled into the app ([0015](0015-merchant-rpcs-before-sign-in-and-acquirer.md), [0018](0018-customer-rpcs-before-sign-in-and-s3.md)): whoever has the build has the tokens, and all testers share one customer.
- JCC's SDK wants the card-linking order registered with `returnUrl=sdk://done`. The core sends another address today, so after the bank's check the customer closes a blank sheet by hand. One value in `LinkCard` of the core's JCC client fixes it.
- The first launch opens customer mode and later launches the mode used last. A shake is ignored while a payment or a capture is on screen. Both were open points of product decision 0010.
- Not verifiable without a real iPhone: the live camera, the depth map, the gesture and head-turn thresholds.

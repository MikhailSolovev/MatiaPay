# 0010: One app for customers and merchants, shake to choose the mode

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

The designs had two apps: a customer app (c screens) and a merchant app (m screens). The backend already serves both sets of RPCs from one process. Before the iOS build starts we had to settle how many apps we ship.

## Options considered

1. Two apps in the App Store, one for customers and one for merchants.
2. One app with two modes, chosen by shaking the phone.

## Decision

Option 2. There is one MatiaPay app. Shaking the phone opens the mode chooser ([s01](../../design/exports/app-mode/s01-choose-mode.png)): "Pay with my face" (customer screens) or "Take payments" (merchant screens). The current mode is ticked, and Cancel keeps it.

## Consequences

- One Xcode project, one App Store listing and one review instead of two.
- A merchant can also be a customer on the same phone.
- [0002](0002-iphone-app-as-mvp-terminal.md) still holds: the merchant mode on the merchant's iPhone is the terminal.

## To decide

- Which mode the app opens in on first launch, and whether it remembers the last mode.
- Whether a shake is ignored while a payment or enrolment is running (m02–m04, c03–c05), so a customer cannot leave the till screen by accident.
- A second way to open the chooser. Shake cannot be found without being told, and iOS lets people turn shake gestures off (Accessibility → Touch → Shake to Undo).

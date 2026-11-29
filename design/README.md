# MatiaPay — Design

How MatiaPay looks. The *what* and *why* live in [`../product`](../product/README.md); this folder holds the screens.

**[`matiapay.fig`](matiapay.fig) is the single source of truth.** Customer and merchant screens ship in **one iOS app with two modes**; a shake opens the mode chooser, s01 ([decision 0010](../product/decisions/0010-one-app-shake-to-choose-mode.md)). Open and edit it in [OpenPencil](https://github.com/open-pencil/open-pencil) (open source, MIT). Figma opens it too.

## Layout

```
design/
├── matiapay.fig            source of truth: both apps, one page per journey
├── brand/README.md         colours, type, components, Liquid Glass rules
├── fonts/                  Poppins (SIL Open Font License); install if OpenPencil shows a fallback font
├── exports/                PNGs of every screen at 3x (1179 × 2556), one folder per journey
│   ├── enrolment/
│   ├── checkout/
│   ├── customer-account/
│   ├── app-mode/
│   ├── jcc-stand-in/
│   └── merchant-business/
├── promo/
│   ├── matiapay-promo.mp4  65 s product preview with voice-over and music, 1920 × 1080, 30 fps
│   └── promo.html          the animation behind it; open in a browser to watch it loop
└── demo/                   49 s silent stage video cut from an iPhone screen recording of the real app
    ├── README.md           what it shows, what is edited, how to render it again
    ├── render.swift        makes the video: cut points, captions and the look
    ├── matiapay-demo.mp4   the video, 1920 × 1080, 30 fps
    └── footage/            the raw recording, git-ignored: it shows a real face and a real ID
```

## Promo video

[`promo/matiapay-promo.mp4`](promo/matiapay-promo.mp4) is a 65-second product preview with voice-over and music, built only from the screen exports. Every scene starts on its spoken line.

| Scene | Screens | Voice-over |
|---|---|---|
| Title | wordmark | "MatiaPay makes paying by face easy, convenient, cheap, compliant, and secure." |
| Promise | text | "No card. No phone. No PIN." |
| Sign up once | c01, c02, c05, c07 | "You sign up once, in the MatiaPay app. First, you agree to exactly what we keep. Then you scan your ID and take a selfie, so every person has only one account. Link your card, and face pay is ready." |
| At the till | m01–m05 | "At the till, the shop types the amount on its own iPhone. No terminal to buy. Then it turns the phone to you. You look at the camera, and show the sign on the screen. It changes every time, so we know it's really you, and that you mean to pay. We check the gesture, that you're a live person, and your face. Paid. Nothing came out of your pocket." |
| Pillars | five cards | "Easy. Convenient. Cheap. Compliant. And secure." |
| End card | m05, c09 | "MatiaPay. Pay with your face." |

How it is made:

- **Animation:** `promo.html` places the exports on a timeline (`window.renderAt(t)`). Its `const T` scene times come from the length of each voice line.
- **Voice:** the Siri voice set as the macOS system voice (Spoken Content), made with `say`, one clip per line, at its natural speed.
- **Music:** an original track composed in code for this video (D major, 104 BPM, D–A–Bm–G), so there is no licence to clear. It builds with the scenes:
  - title: pads
  - promise: plucked arpeggio
  - sign up: bass and kick
  - at the till: full groove
  - pillars: lift
  - end card: final chord

  It dips about 6 dB under every spoken line (voice ≈ −20 dBFS, music ≈ −31 dBFS under speech, −25 dBFS between lines).
- **Video:** rendered frame by frame with headless Chrome, encoded and joined with the audio using AVFoundation.

**After changing screens in `matiapay.fig`, re-export the PNGs first, then re-render the video**, otherwise the video shows the old screens.

## Pages in `matiapay.fig`

| Page | What it shows |
|---|---|
| Cover | Title and style notes |
| Enrolment | Customer app, c01–c07 without c04, left to right. Under them, how the capture progress of c03 and c05 starts and ends |
| Checkout | Two lanes: **merchant iPhone** (m01–m07) on top, **customer phone** (c08–c09) below |
| Account & business | c10, m08–m09 |
| App mode | s01, the mode chooser both modes share |
| JCC stand-in | j01, the test card picker of the local stand-in for JCC. Not an app screen |

Every screen frame is named `<id> <name>` (e.g. `m03 Show gesture`). `c` = customer mode, `m` = merchant mode, `s` = shared by both, `j` = a page of the JCC stand-in, not of the app. Ids never change and are never reused (`c04`, `c11`, `m10` were removed), so links keep working.

## Screens

| Id | Screen | Export |
|---|---|---|
| c01 | Welcome | [enrolment/c01-welcome.png](exports/enrolment/c01-welcome.png) |
| c02 | Consent (three separate opt-ins) | [enrolment/c02-consent.png](exports/enrolment/c02-consent.png) |
| c03 | ID scan. The box takes the button orange as the page is read, clockwise from the top | [enrolment/c03-id-scan.png](exports/enrolment/c03-id-scan.png); states: [looking](exports/enrolment/c03-id-scan-looking.png), [read](exports/enrolment/c03-id-scan-read.png) |
| c05 | Selfie with head-turn check. Ticks round the face, as in Face ID: they grow and take the button orange as the head turns | [enrolment/c05-selfie.png](exports/enrolment/c05-selfie.png); states: [start](exports/enrolment/c05-selfie-start.png), [done](exports/enrolment/c05-selfie-done.png) |
| c06 | Link card (then JCC's card form) | [enrolment/c06-link-card.png](exports/enrolment/c06-link-card.png) |
| c07 | Face pay ready | [enrolment/c07-face-pay-ready.png](exports/enrolment/c07-face-pay-ready.png) |
| m01 | Amount entry | [checkout/m01-amount-entry.png](exports/checkout/m01-amount-entry.png) |
| m02 | Turn to customer popup | [checkout/m02-turn-to-customer.png](exports/checkout/m02-turn-to-customer.png) |
| m03 | Show gesture | [checkout/m03-show-gesture.png](exports/checkout/m03-show-gesture.png) |
| m04 | Checking | [checkout/m04-checking.png](exports/checkout/m04-checking.png) |
| m05 | Paid | [checkout/m05-paid.png](exports/checkout/m05-paid.png) |
| m06 | Confirm on your phone | [checkout/m06-confirm-on-your-phone.png](exports/checkout/m06-confirm-on-your-phone.png) |
| m07 | Not recognised | [checkout/m07-not-recognised.png](exports/checkout/m07-not-recognised.png) |
| c08 | Confirm payment (sheet) | [checkout/c08-confirm-payment.png](exports/checkout/c08-confirm-payment.png) |
| c09 | Payment done | [checkout/c09-payment-done.png](exports/checkout/c09-payment-done.png) |
| c10 | History, "…" menu with Remove card / Delete my face data | [customer-account/c10-history.png](exports/customer-account/c10-history.png) |
| m08 | Transactions | [merchant-business/m08-transactions.png](exports/merchant-business/m08-transactions.png) |
| m09 | Transaction details and refund | [merchant-business/m09-transaction-details.png](exports/merchant-business/m09-transaction-details.png) |
| s01 | Choose mode (popup after a shake) | [app-mode/s01-choose-mode.png](exports/app-mode/s01-choose-mode.png) |
| j01 | Test card picker (JCC stand-in, local runs only) | [jcc-stand-in/j01-test-card-picker.png](exports/jcc-stand-in/j01-test-card-picker.png) |

## Journeys

### JCC stand-in (local runs only)

In a local run with a phone, "Add card" on c06 opens j01 instead of JCC's own card form: a web page of the stand-in ([tech 0026](../app/docs/decisions/0026-jcc-stand-in-for-local-runs.md)) in the app's web sheet. The customer taps one of three test cards, and the card decides how its payments end: paid, declined, or a wait for the payer's confirmation in customer mode (the stand-in's 3-D Secure). The page itself is built in `app/backend/jccstandin` and uses the system font, not Poppins.

### App mode (both modes)

Shake the phone on any screen → s01 Choose mode → "Pay with my face" opens the customer screens (c), "Take payments" opens the merchant screens (m). The current mode is ticked; Cancel closes the popup. The export shows it over m01.

### Enrolment (customer app)

c01 Welcome → c02 Consent → c03 ID scan → c05 Selfie → c06 Link card (then JCC's card form) → c07 Face pay ready

### Checkout (both apps)

```mermaid
flowchart LR
    subgraph M["Merchant iPhone"]
        m01[m01 Amount entry] --> m02[m02 Turn to customer popup] --> m03[m03 Show gesture] --> m04[m04 Checking]
        m04 -->|approved| m05[m05 Paid]
        m04 -->|step-up or 3DS| m06[m06 Confirm on your phone]
        m04 -->|not recognised| m07[m07 Not recognised]
        m07 -->|try again| m03
    end
    subgraph C["Customer phone"]
        c08[c08 Confirm payment] --> c09[c09 Payment done]
    end
    m06 -. payer opens the app .-> c08
    c08 -. approved .-> m05
    m05 -. receipt .-> c09
```

### Customer account

c10 History, with a "…" menu for "Remove card" and "Delete my face data". No settings screen in the MVP, but face-data deletion must stay reachable ([compliance](../product/compliance/biometric-privacy-and-risk.md)).

### Merchant business

m08 Transactions → m09 Transaction details and refund. No settings screen in the MVP.

The system behind these screens (backend, matching, JCC) is in [face-payment-tech-research.md](../product/discovery/face-payment-tech-research.md) and [jcc-gateway-integration.md](../product/discovery/jcc-gateway-integration.md).

## Workflow

1. **Edit `matiapay.fig` in OpenPencil.** Keep each screen in its journey page and lane, keep the frame name `<id> <name>`, and follow [brand](brand/README.md).
2. **Re-export changed screens** at 3x into `exports/<journey>/<id>-<screen>.png` (File → Export in the app, or `openpencil export matiapay.fig --node <frame id> -s 3 -o exports/…`).
3. **Commit** `matiapay.fig` and the PNGs together.
4. **Link from PRDs:** a PRD in `product/requirements/` links to the export or the screen id. Don't copy images into PRDs.

### Working with `.fig` in git

- It is binary (`.gitattributes` marks `*.fig binary`): git can't show a diff or merge two edits. **Only one person edits `matiapay.fig` at a time**; the PNG exports show what changed.
- Plain git is fine while the file is small (≈200 KB now). If it grows past tens of MB, move it to Git LFS (`brew install git-lfs`, then `git lfs track "*.fig"`).

## Rules

- **No real faces or real ID documents** in designs or reference images. Use silhouettes, illustrations or obviously fake sample data. Face and ID images are biometric/personal data ([compliance](../product/compliance/biometric-privacy-and-risk.md)).
- **Card entry is JCC's own form** (Mobile SDK Payment). We design the screens before and after it, not the card fields ([JCC integration](../product/discovery/jcc-gateway-integration.md)).
- **Wording on consent screens** needs legal review before release; the designs carry draft text.

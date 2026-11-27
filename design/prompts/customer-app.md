# Customer App — Stitch Prompts

How to use: see [design README](../README.md#workflow). Paste the project prompt first, then one screen prompt at a time.

## Project prompt (paste first)

```text
Design an iPhone app called MatiaPay for consumers. MatiaPay lets people pay in shops by showing their face to the shop's iPhone and making a hand gesture — no card, phone or PIN at the till. This app is where the customer signs up once (government ID scan, selfie, link a bank card), confirms payments when their bank asks, sees their payment history and controls their face data.

Visual style: clean, calm fintech that feels trustworthy and simple. iOS native patterns and SF Pro font. Light mode. White background, one accent colour: deep teal #0F766E for primary buttons and highlights, green #16A34A for success, red #DC2626 for errors. Large, readable type, generous spacing, rounded cards (16 px radius), soft shadows. Simple line icons. No real photos of people: use neutral face silhouettes or illustrations. Currency is EUR, shown as €12.50.

Start with the welcome screen described next.
```

## Screens

### Enrolment flow (`exports/enrolment/`)

**c01 — Welcome**
```text
Welcome screen. Illustration of a person at a shop counter paying by looking at a phone and showing a peace-sign gesture. Headline "Pay with your face". Three short benefit lines with icons: "No card or phone at the till", "Protected by a gesture only you make in the moment", "Your face data stays encrypted and you can delete it anytime". Primary button "Get started", secondary text link "I already have an account".
```

**c02 — Consent**
```text
Consent screen before any data is collected. Title "Before we start". Three separate cards, each with its own toggle that is OFF by default and a "Learn more" link: 1) "Face data — we create a face template to recognise you at checkout", 2) "Government ID — we check your ID once to make sure each person has only one account", 3) "Photos — we keep your enrolment photo encrypted so we can update your template when our technology improves". Note at the bottom: "You can delete your face data anytime in Settings." Primary button "Continue" disabled until all three toggles are on.
```

**c03 — ID scan**
```text
ID document scan screen. Full-screen camera view with a rounded rectangle frame for the document and a highlighted strip at the bottom of the frame for the machine-readable zone. Instruction on top: "Scan the photo page of your passport or ID card". Small tips under it: "Good light, no glare". Show a sample fake document inside the frame with the name "SAMPLE SPECIMEN" and no real face. Bottom: secondary button "Enter details manually".
```

**c04 — ID chip**
```text
NFC chip reading screen. Illustration of an iPhone held on top of a passport. Title "Hold your iPhone on your ID". Text "Your document has a chip. Reading it confirms the document is genuine." Progress ring showing "Reading chip… 60%". Secondary link "My document has no chip".
```

**c05 — Selfie**
```text
Selfie capture screen with liveness check. Front camera view with an oval face guide in the centre, darkened area outside the oval. A neutral face silhouette inside the oval. Instruction above: "Slowly turn your head to the left". A progress ring around the oval, one third filled. Small text at the bottom: "We match your selfie to your ID photo." No buttons except "Cancel" in the top-left.
```

**c06 — Link card**
```text
Link a bank card screen, shown before the bank's secure card form opens. Title "Add a card for face payments". Illustration of a generic bank card (no real brand). Text: "Your card is stored by JCC, our licensed payment partner. MatiaPay never sees your card number." Small lock icon with "Your bank may ask you to confirm". Primary button "Add card", logos row placeholder "Visa · Mastercard".
```

**c07 — Face pay enabled**
```text
Success screen. Large green check mark. Title "Face pay is ready". Card summary: "Visa •••• 4242" and "Daily face-pay limit €150". Short how-to with three numbered steps and icons: "1 Tell the cashier you pay by face", "2 Look at their iPhone", "3 Show the gesture on screen". Primary button "Done".
```

### Payment confirmation (`exports/checkout/`)

**c08 — Confirm payment**
```text
Payment confirmation screen, opened from a push notification while the customer stands at the till. Merchant name "Café Lemon" with a shop icon, large amount "€42.00", date and time. Text "Is this you paying now?" Two large buttons: primary "Confirm payment", secondary red outline "This wasn't me". Small note: "Your bank may ask you to confirm in its app."
```

**c09 — Payment done**
```text
Payment result screen. Green check, "Paid €42.00 at Café Lemon", time, card "Visa •••• 4242". Buttons "View receipt" and "Done". A small grey link "Report a problem".
```

### Account (`exports/customer-account/`)

**c10 — History**
```text
Payment history screen with a large title "Payments". List grouped by day, each row: shop icon, merchant name, time, amount on the right, small "face" icon for face payments. One row shows a status chip "Refunded". Tab bar at the bottom: "Payments", "Cards", "Settings".
```

**c11 — Settings and face data**
```text
Settings screen. Sections: "Face pay" with a toggle "Face pay on" and a row "Daily face-pay limit €150"; "Cards" with "Visa •••• 4242"; "Privacy" with rows "Download my data" and a red row "Delete my face data". Under the red row a short explanation: "Deletes your face template and photos. You will need to enrol again to pay by face."
```

## Screen status

| # | Screen | Stitch link | Export | Status |
|---|---|---|---|---|
| c01 | Welcome | | | todo |
| c02 | Consent | | | todo |
| c03 | ID scan | | | todo |
| c04 | ID chip | | | todo |
| c05 | Selfie | | | todo |
| c06 | Link card | | | todo |
| c07 | Face pay enabled | | | todo |
| c08 | Confirm payment | | | todo |
| c09 | Payment done | | | todo |
| c10 | History | | | todo |
| c11 | Settings and face data | | | todo |

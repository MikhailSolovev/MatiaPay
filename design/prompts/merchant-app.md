# Merchant App — Stitch Prompts

How to use: see [design README](../README.md#workflow). Paste the project prompt first, then one screen prompt at a time.

## Project prompt (paste first)

```text
Design an iPhone app called MatiaPay Business for small shops, cafés and market stalls. It turns the merchant's own iPhone into a payment terminal: the merchant types the amount, turns the phone to the customer, and the customer pays by looking at the front camera and showing the hand gesture the screen asks for. No card terminal is needed.

There are two kinds of screens: merchant-facing (amount entry, transactions, settings) with normal iOS sizes, and customer-facing (the payment prompt and result) that are read at arm's length, so text and icons are extra large and high-contrast.

Visual style: clean, calm fintech that feels trustworthy and simple. iOS native patterns and SF Pro font. Light mode. White background, one accent colour: deep teal #0F766E for primary buttons and highlights, green #16A34A for success, red #DC2626 for errors. Large, readable type, generous spacing, rounded cards (16 px radius), soft shadows. Simple line icons. No real photos of people: use neutral face silhouettes or illustrations. Currency is EUR, shown as €12.50.

Start with the amount entry screen described next.
```

## Screens

### Checkout flow (`exports/checkout/`)

**m01 — Amount entry** (merchant-facing)
```text
Amount entry screen for the merchant. Very large amount display "€12.50" at the top. Big numeric keypad with 0–9, decimal point and backspace. Optional single-line field "Note (e.g. table 4)". Large primary button at the bottom "Charge €12.50" with a small face icon. Top bar shows the shop name "Café Lemon" and a small "Today €346.20" summary.
```

**m02 — Turn to customer** (merchant-facing)
```text
Short transition screen. Illustration of a hand turning an iPhone around towards a customer. Text "Turn the phone to your customer" with a curved arrow. Small "Cancel" button.
```

**m03 — Show gesture** (customer-facing)
```text
Customer-facing payment screen. Top: large text "Pay €12.50 to Café Lemon?". Centre: front camera preview with an oval face guide, a neutral face silhouette inside it. Next to the oval, a big icon of the requested hand gesture (peace sign ✌️) with the text "Show ✌️ next to your face". A circular countdown ring "3 s" around the gesture icon. Bottom: small text "Not paying by face? Ask the cashier for another way." High contrast, all text readable from 50 cm.
```

**m04 — Checking** (customer-facing)
```text
Processing screen. The camera preview is frozen and slightly blurred with the face oval outlined in teal. Centre: a spinner and the text "Checking…". Below: small steps with ticks appearing one by one: "Gesture ✓", "Live person ✓", "Matching…".
```

**m05 — Paid** (customer-facing)
```text
Success screen. Full-screen green background, huge white check mark, text "Paid €12.50", smaller "Thank you, Anna". Bottom: small text "Receipt sent to your MatiaPay app". The screen returns to the merchant automatically after 3 seconds (show a thin progress bar).
```

**m06 — Confirm on your phone** (customer-facing)
```text
Step-up screen. Large phone-with-notification illustration. Text "Confirm on your phone" and below "Open the MatiaPay notification to approve €42.00". A waiting spinner. Small "Cancel" link.
```

**m07 — Not recognised** (customer-facing)
```text
Declined screen. Neutral grey (not alarming red) background, large icon of a face with a question mark. Text "We couldn't confirm it's you". Two buttons: primary "Try again", secondary "Pay another way". Small text "No money was taken."
```

### Business (`exports/merchant-business/`)

**m08 — Transactions**
```text
Merchant transactions screen. Large title "Today", total "€346.20" and "28 payments". List rows: time, amount, customer first name initial ("Anna K."), status chip ("Paid", "Refunded", "Declined" in grey). Tapping a row opens details. Tab bar: "Charge", "Transactions", "Settings".
```

**m09 — Transaction details and refund**
```text
Transaction details screen. Amount "€12.50", status "Paid", date and time, customer "Anna K.", payment ID. Section "Verification" with small rows: "Gesture ✓", "Live person ✓", "Face match ✓". Primary red outline button "Refund", which opens a sheet with "Full refund €12.50" and "Partial refund" with an amount field.
```

**m10 — Settings**
```text
Merchant settings screen. Sections: "Shop" with name, address and logo; "Payouts" with masked bank account and "Next payout: Thursday"; "Limits" showing "Daily limit €2,000 (new merchant)" with a short explanation that limits grow over time; "Device" with "This iPhone is verified" and a green shield icon; "Help" and "Log out".
```

## Screen status

| # | Screen | Stitch link | Export | Status |
|---|---|---|---|---|
| m01 | Amount entry | | | todo |
| m02 | Turn to customer | | | todo |
| m03 | Show gesture | | | todo |
| m04 | Checking | | | todo |
| m05 | Paid | | | todo |
| m06 | Confirm on your phone | | | todo |
| m07 | Not recognised | | | todo |
| m08 | Transactions | | | todo |
| m09 | Transaction details and refund | | | todo |
| m10 | Settings | | | todo |

# Brand

The style every screen in [`matiapay.fig`](../matiapay.fig) follows: iOS 26 Liquid Glass, clean, one accent colour.

## Colour

| Token | Value | Use |
|---|---|---|
| Accent | `#FF5000` | Icons, toggles, rings, progress: graphics only, never text. Accents only, never large fills |
| Accent button | `#D24200` | Primary button fill, white label (4.65:1). Also the capture progress of enrolment: the box of c03, the ticks and step dash of c05 |
| Accent text | `#C43C00` | Links, selected tab label, step numbers (≥ 4.6:1 on every background) |
| Accent on dark | `#FF7A33` | Rings and highlights on the checkout camera screens |
| Accent tint | `#FFE3D6` | Icon tiles, progress tracks |
| Background | `#F2F5FA` | App background |
| Surface | `#FFFFFF` | Content cards, popups, menus |
| Ink | `#121416` | Text; camera screens background `#1C1E21` |
| Ink secondary | `#62666B` | Secondary text, solid, not transparent (≥ 5.1:1) |
| Success | `#16A34A` | Checks and icons; `#15803D` for the full-screen m05 Paid (white text 5:1); `#166534` for "Paid" chip text |
| Error | `#DC2626` | Destructive actions, "Declined" chips |

All text meets WCAG AA (4.5:1); `openpencil lint design/matiapay.fig --rule color-contrast` must stay at 0 errors.

## Type

**Poppins** only ([fonts](../fonts/)): 700 for titles, 600 for headlines and buttons, 500 for emphasis, 400 for body. Large title 34/41, title 28/34, body 17/22, secondary 15/20, footnote 13/18, tab labels 12/15. **Nothing below 12 px**, illustrations included.

## Shapes

- Content cards: 15 px radius, white, soft shadow.
- Buttons: capsules, 54 px high (60 px on customer-facing merchant screens).
- Glass controls: circles (46 px) and capsules; sheets and popups 36–48 px radius, inset from the screen edge.

## Liquid Glass rules

- Glass only on the **control layer**: nav buttons, tab bar, pills, sheets, popups, menus. Content stays on solid cards.
- The tab bar floats as a glass capsule above the content.
- Over a camera feed use dark glass; text and icons white.
- Popups and menus are near-opaque white, so text behind them never shows through.

## Imagery

- No real faces or ID documents: grey silhouettes and an obviously fake "SPECIMEN" document.
- Gestures are drawn as line icons, not emoji.

## To decide

- Logo and app icon
- Dark mode
- Tone of voice for app texts

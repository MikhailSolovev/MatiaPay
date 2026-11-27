# MatiaPay — Design

How MatiaPay looks. The *what* and *why* live in [`../product`](../product/README.md); this folder holds the screens.

**All designs of both apps live in one file, [`matiapay.fig`](matiapay.fig)**, arranged by journey, so the complete flow can be read on one canvas: what the merchant's iPhone shows and what the customer's phone shows, side by side, in time order.

## Layout

```
design/
├── matiapay.fig            source of truth: both apps, one page per journey
├── brand/README.md         colours, fonts, Stitch style block
├── prompts/
│   ├── customer-app.md     Stitch prompts + status of customer screens (c01…)
│   └── merchant-app.md     Stitch prompts + status of merchant screens (m01…)
└── exports/                PNGs of approved screens, one folder per journey
    ├── enrolment/          c01-welcome.png, c02-consent.png, …
    ├── checkout/           m01-amount-entry.png, …, c08-confirm-payment.png, …
    ├── customer-account/
    └── merchant-business/
```

Screen ids: `c` = customer app, `m` = merchant app, plus the number from the prompt file. Ids never change, so links keep working when screens move on the canvas.

## Pages in `matiapay.fig`

| Page | What it shows |
|---|---|
| 0 Cover | Index of journeys, status legend |
| 1 Brand | Colours, type, icons, components |
| 2 Enrolment | Customer app, c01–c07, left to right |
| 3 Checkout | Two lanes: **merchant iPhone** on top, **customer phone** below, with arrows for every branch |
| 4 Customer account | c10–c11 |
| 5 Merchant business | m08–m10 |

## Journeys

### Enrolment (customer app)

c01 Welcome → c02 Consent → c03 ID scan → c04 ID chip → c05 Selfie → c06 Link card (then JCC's card form) → c07 Face pay enabled

### Checkout (both apps)

```mermaid
flowchart LR
    subgraph M["Merchant iPhone"]
        m01[m01 Amount entry] --> m02[m02 Turn to customer] --> m03[m03 Show gesture] --> m04[m04 Checking]
        m04 -->|approved| m05[m05 Paid]
        m04 -->|step-up or 3DS| m06[m06 Confirm on your phone]
        m04 -->|not recognised| m07[m07 Not recognised]
        m07 -->|try again| m03
    end
    subgraph C["Customer phone"]
        c08[c08 Confirm payment] --> c09[c09 Payment done]
    end
    m06 -. push notification .-> c08
    c08 -. approved .-> m05
    m05 -. receipt .-> c09
```

### Customer account

c10 History ↔ c11 Settings and face data

### Merchant business

m08 Transactions → m09 Transaction details and refund; m10 Settings

The system behind these screens (backend, matching, JCC) is in [face-payment-tech-research.md](../product/discovery/face-payment-tech-research.md) and [jcc-gateway-integration.md](../product/discovery/jcc-gateway-integration.md).

## Tools

- **[Google Stitch](https://stitch.withgoogle.com)** drafts screens from text prompts.
- **[OpenPencil](https://github.com/open-pencil/open-pencil)** (open source, MIT) edits `matiapay.fig` locally, no Figma account needed for day-to-day work. It is still in active development and Figma compatibility isn't complete, so after editing, check that the file still opens correctly before committing.

## Workflow

1. **One Stitch project per app** (customer app, merchant app), **Mobile**. The two apps have different users, so they get different project prompts.
2. **Paste the project prompt first** (top of `prompts/<app>.md`; it already includes the [brand](brand/README.md) style block), **then one screen prompt at a time**. Stitch gives better results for one screen than for a whole flow.
3. **Iterate in Stitch** in the chat, or select an element and describe the change. If a change should apply to every screen, update the prompt or the style block here too.
4. **Move it into `matiapay.fig`:** in Stitch use *Copy to Figma*, paste into Figma, then *File → Save local copy* over `matiapay.fig` (first time only a Figma account is needed for this). Try pasting straight into OpenPencil first; if it works, skip Figma.
5. **Place it on its journey page** in OpenPencil, in the right lane and order, frame named with its id (`m03 Show gesture`). Draw the arrows for its branches.
6. **Export the PNG** of approved screens to `exports/<journey>/<id>-<screen>.png`.
7. **Update the status table** in `prompts/<app>.md`: Stitch link, export path, status (`draft` / `approved`).
8. **Commit** `matiapay.fig` and the PNGs together.
9. **Link from PRDs:** a PRD in `product/requirements/` links to `design/exports/<journey>/`. Don't copy images into PRDs.

### Working with `.fig` in git

- It is binary (`.gitattributes` marks `*.fig binary`): git can't show a diff or merge two edits. **Only one person edits `matiapay.fig` at a time**; the PNG exports show what changed.
- Plain git is fine while the file is small. If it grows past tens of MB, move it to Git LFS (`brew install git-lfs`, then `git lfs track "*.fig"`).

## Rules

- **No real faces or real ID documents** in designs, prompts, or uploaded reference images. Use silhouettes, illustrations or obviously fake sample data. Face and ID images are biometric/personal data ([compliance](../product/compliance/biometric-privacy-and-risk.md)).
- **Card entry is JCC's own form** (Mobile SDK Payment). We design the screens before and after it, not the card fields ([JCC integration](../product/discovery/jcc-gateway-integration.md)).
- **Wording on consent screens** needs legal review before release; the designs carry draft text.
- Stitch is the drafting tool; `matiapay.fig` is the source; once a screen is `approved`, its PNG export is the version PRDs and developers use.

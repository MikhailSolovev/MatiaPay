# MatiaPay — Design

How MatiaPay looks. The *what* and *why* live in [`../product`](../product/README.md); this folder holds the screens.

## Layout

| Folder | What goes here |
|---|---|
| [customer-app](customer-app/) | The payer's iPhone app: sign-up, ID scan, selfie, card linking, payment confirmation, history, settings |
| [merchant-app](merchant-app/) | The merchant's iPhone app (our MVP terminal): amount entry, face + gesture prompt, result, transactions |
| [brand](brand/) | Logo, colours, fonts, and the shared style block pasted into every Stitch prompt |

Each app folder has one design file (the source of truth) and PNG exports, one sub-folder per flow, screens numbered in flow order:

```
customer-app/
├── customer-app.fig      design source, one page per flow
├── stitch-prompts.md
└── enrolment/
    ├── 01-welcome.png
    ├── 02-consent.png
    └── …
```

## Tools

- **[Google Stitch](https://stitch.withgoogle.com)** drafts screens from text prompts.
- **`.fig` files in this repo** are the source of truth. One per app: `customer-app/customer-app.fig`, `merchant-app/merchant-app.fig`.
- **[OpenPencil](https://github.com/open-pencil/open-pencil)** (open source, MIT) edits the `.fig` files locally, no Figma account needed for day-to-day work. It is still in active development and Figma compatibility isn't complete, so after editing, check that the file still opens correctly before committing.

## Designing with Stitch

The prompts are ready in each app's `stitch-prompts.md`.

1. **Create one Stitch project per app** (customer app, merchant app) and pick **Mobile**.
2. **Paste the project prompt first.** It is at the top of `stitch-prompts.md` and already includes the style block from [brand](brand/README.md), so every screen shares one look.
3. **Then one screen per prompt**, in order. Stitch gives better results for one screen at a time than for a whole flow at once.
4. **Iterate in Stitch:** ask for changes in the chat, or select an element and describe the change. If you settle on a change that should apply to every screen, update the prompt or the style block here too, so the next screens get it.
5. **Move it into the `.fig` file:** in Stitch use *Copy to Figma*, paste into a Figma file, then *File → Save local copy* over `<app>/<app>.fig` (first time only a Figma account is needed for this). Try pasting straight into OpenPencil first; if it works, skip Figma.
6. **Polish in OpenPencil:** open `<app>/<app>.fig`, put each flow on its own page, name frames `NN-<screen>`.
7. **Export PNGs** of finished screens into `<app>/<flow>/NN-<screen>.png`.
8. **Record it** in the screen table of `stitch-prompts.md`: Stitch link, export path, status (`draft` / `approved`).
9. **Commit** the `.fig` and the PNGs together.
10. **Link from PRDs:** a PRD in `product/requirements/` links to `design/<app>/<flow>/`. Don't copy images into PRDs.

### Working with `.fig` files in git

- They are binary: git can't show a diff or merge two edits. **Only one person edits a `.fig` file at a time**; the PNG exports show what changed.
- Plain git is fine while the files are small. If they grow past tens of MB, move them to Git LFS (`brew install git-lfs`, then `git lfs track "*.fig"`).

## Rules

- **No real faces or real ID documents** in designs, prompts, or uploaded reference images. Use silhouettes, illustrations or obviously fake sample data. Face and ID images are biometric/personal data ([compliance](../product/compliance/biometric-privacy-and-risk.md)).
- **Card entry is JCC's own form** (Mobile SDK Payment). We design the screens before and after it, not the card fields ([JCC integration](../product/discovery/jcc-gateway-integration.md)).
- **Wording on consent screens** needs legal review before release; the designs carry draft text.
- Stitch is the drafting tool; the `.fig` file is the source; once a screen is `approved`, its PNG export is the version PRDs and developers use.

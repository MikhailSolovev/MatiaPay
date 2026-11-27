# MatiaPay

Payments authorised by facial recognition.

## Layout

- `app/` — source code (empty so far).
- `product/` — product management docs: vision, strategy, discovery, requirements, roadmap, compliance, metrics, decisions, releases. Start at `product/README.md`.
- `design/` — all screens of both apps in one file, `design/matiapay.fig` (one page per journey, edited in OpenPencil), drafted in Google Stitch from `design/prompts/`. Start at `design/README.md`.
- `prompts/` — reusable prompts (PRD writing and prioritisation, compliance research); fill the `{{...}}` inputs first.

## Working rules

- Face data is biometric data. Any change to face capture, matching, storage or payment authorisation must be checked against `product/compliance/biometric-privacy-and-risk.md`.
- Feature specs go in `product/requirements/`, one PRD per feature.
- Non-obvious product decisions are logged in `product/decisions/`.

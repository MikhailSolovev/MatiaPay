# MatiaPay

Payments authorised by facial recognition.

## Layout

- `app/` — source code (empty so far).
- `product/` — product management docs: vision, strategy, discovery, requirements, roadmap, compliance, metrics, decisions, releases. Start at `product/README.md`.
- `design/` — screens for the customer app and the merchant app, designed in Google Stitch; ready Stitch prompts in each app's `stitch-prompts.md`. Start at `design/README.md`.
- `prompts/` — reusable prompts (PRD writing and prioritisation, compliance research); fill the `{{...}}` inputs first.

## Working rules

- Face data is biometric data. Any change to face capture, matching, storage or payment authorisation must be checked against `product/compliance/biometric-privacy-and-risk.md`.
- Feature specs go in `product/requirements/`, one PRD per feature.
- Non-obvious product decisions are logged in `product/decisions/`.

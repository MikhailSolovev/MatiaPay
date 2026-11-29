# MatiaPay

Payments authorised by facial recognition.

## Layout

- `app/` — source code: `backend/core/` (Go API + orchestrator for the merchant and customer apps), `backend/face/` (Python face models), `backend/jccstandin/` (a stand-in for JCC's gateway, for local runs with a phone only), `proto/` (gRPC contracts, plus the generated Go/Swift/Python code in `proto/gen/` that every app imports), `mobile/iOS/` (the one iOS app for both modes; start at `app/mobile/iOS/README.md`), `hackathon-web-demo/` (stage demo, not the MVP), `docs/decisions/` (technical decision log). Start at `app/docs/decisions/`.
- `product/` — product management docs: vision, strategy, discovery, requirements, roadmap, compliance, metrics, decisions, releases. Start at `product/README.md`.
- `design/` — all screens of the app (one app, customer and merchant modes, product decision 0010) in one file, `design/matiapay.fig` (the source of truth, one page per journey, edited in OpenPencil), PNG exports in `design/exports/`. Start at `design/README.md`.
- `prompts/` — reusable prompts (PRD writing and prioritisation, compliance research); fill the `{{...}}` inputs first.

## Working rules

- Face data is biometric data. Any change to face capture, matching, storage or payment authorisation must be checked against `product/compliance/biometric-privacy-and-risk.md`.
- Feature specs go in `product/requirements/`, one PRD per feature.
- Non-obvious product decisions are logged in `product/decisions/`: anything a customer or merchant would notice, or that changes money, legal or compliance risk.
- Commands run through Task: `task --list` at the repo root. After changing a `.proto` in `app/proto/`, run `task proto:lint proto:gen` and commit the generated code with it.
- Technical decisions that only change how we build it go in `app/docs/decisions/`, same template and numbering. Refer to them as "tech NNNN" to tell them apart from product decisions.

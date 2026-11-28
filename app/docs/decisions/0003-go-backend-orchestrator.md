# 0003: Go backend is the client API and the orchestrator

- **Status:** accepted
- **Date:** 2026-11-27
- **Deciders:** product owner

## Context

Something has to own the payment flow: challenge and nonce, App Attest check, calling the face service, 1:N search, the decision, the JCC payment, evidence storage.

## Options considered

1. Python does everything, next to the models.
2. Go backend owns the API and the flow; Python only runs models.

## Decision

Option 2. The Go backend in `app/backend/` serves the gRPC API for the apps, calls the face service for liveness and embeddings, and talks to MongoDB, S3 and JCC. It holds the decision engine: thresholds (`T_accept`, `T_reject`, margin), the multi-face rule, step-up and decline.

## Consequences

- 1:1 match (selfie vs ID photo) is a dot product in Go; 1:N is MongoDB `$vectorSearch`.
- The face service has no database or S3 access; only the backend does.
- Two languages in the repo: Go for business logic, Python only for models.

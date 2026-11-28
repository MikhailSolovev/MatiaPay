# 0002: gRPC between the iOS app and the backend, contracts in `app/proto/`

- **Status:** accepted
- **Date:** 2026-11-27
- **Deciders:** product owner

## Context

The merchant iPhone app sends face frames, depth data, the gesture result and an App Attest assertion, and receives the challenge and the payment result. We want typed contracts shared by Swift and Go.

## Options considered

1. REST + JSON with OpenAPI.
2. gRPC with protobuf contracts in one folder.

## Decision

Option 2. All `.proto` files live in `app/proto/`. Swift (grpc-swift) and Go code is generated from them. The backend → face service call ([0001](0001-python-face-service.md)) uses gRPC too, with Python code generated from the same folder.

## Consequences

- One source of truth for the API; breaking changes are visible in one diff.
- The App Attest assertion and nonce travel in request fields or metadata, defined in the contract.
- **Unary calls for the MVP, no streaming.** A checkout attempt sends the 2–3 frames the phone picks, face-area depth, the gesture result and the App Attest assertion in one request (roughly under 1 MB); enrolment sends the ID photo and the selfie in separate calls. Max message size is raised from the 4 MB default to about 8 MB.
- Why not streaming now: it would save roughly 0.5 s of upload on 4G, while costing an assertion over a running hash of all chunks, no simple retry after a dropped connection, long HTTP/2 streams at the load balancer, and stream code in three languages. With unary, the phone signs one hash of nonce + request and a dropped call is retried; the one-time nonce stops double processing.
- Ready for streaming later: requests carry `repeated Frame frames`, so a streaming call can be added without changing the frame messages. Revisit when gesture or liveness checks move to the server on video; then one bidirectional stream per checkout attempt (challenge down, frames up, early answer) is the natural fit.
- The backend → face service call stays unary: same network, nothing to gain.
- The face service contract is internal: the iOS app never calls it, and it is not exposed outside the backend's network.
- Three code generators (Swift, Go, Python) run from `app/proto/`.

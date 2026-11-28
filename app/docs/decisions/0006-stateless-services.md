# 0006: All services are stateless; only the databases hold state

- **Status:** accepted
- **Date:** 2026-11-27
- **Deciders:** product owner

## Context

We want to restart, redeploy or scale any service without losing anything.

## Decision

The backend and the face service keep no state between requests: no local files, no in-memory sessions. All state lives in MongoDB and S3.

## Consequences

- The one-time challenge nonce, merchant daily limits and payment attempts are stored in MongoDB (nonce with a TTL index), not in backend memory.
- Any instance can serve any request, so scaling is adding containers.
- Model files in the face container are read-only inputs, not state.

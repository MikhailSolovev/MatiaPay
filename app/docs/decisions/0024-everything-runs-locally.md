# 0024: Everything runs locally, nothing is deployed

- **Status:** accepted
- **Date:** 2026-11-29
- **Deciders:** product owner

## Context

[0012](0012-railway-for-mvp-deploy.md) put the services on Railway. On 2026-11-28 the Railway project was created with the `face` and `core` services; `face` ran for a few minutes, `core` was never deployed. On 2026-11-29 the product owner decided to run everything locally and the Railway project was deleted.

<!-- TODO: the reason for the decision was not written down. -->

## Options considered

1. Railway hosts the services (0012).
2. Everything runs on the developer's machine.

## Decision

Option 2. The services run with `task up` (Docker Compose, [0004](0004-docker-compose-local-run.md)) or natively with `task core:run` and `task face:run`, against the local MongoDB ([0023](0023-local-databases-for-local-runs.md)).

## Consequences

- No hosting cost, and no test face data on a host's servers.
- Atlas and AWS S3 are not used: there is no deployed service to use them ([0005](0005-cloud-mongo-and-s3.md), 0023).
- A real iPhone cannot reach a backend on the internet. It needs the Mac's address on the local network, and both local setups listen on loopback only today (`config.local.yaml`, the ports of `docker-compose.yml`), because the static tokens are the only check. Opening them to the network is a change to make when a phone is first used.
- What 0012 built into the images stays: the face image downloads its models at build, both services listen on `[::]`, the core takes its whole configuration from the environment, and `.railwayignore` is kept. Hosting again needs a new decision, not new code.

# 0004: Docker Compose for local runs

- **Status:** accepted; MongoDB is in Compose since [0023](0023-local-databases-for-local-runs.md)
- **Date:** 2026-11-27
- **Deciders:** product owner

## Context

Locally we need the Go backend and the Python face service running together, with the same images we will later deploy.

## Options considered

1. Run each service natively (Go binary, Python venv).
2. Docker containers started with one `docker compose up`.

## Decision

Option 2. Each service has a Dockerfile; a `docker-compose.yml` starts the backend and the face service. Databases are not in Compose: they are cloud services ([0005](0005-cloud-mongo-and-s3.md)).

## Consequences

- On a Mac the containers are Linux arm64 and CPU only (no CoreML); fine for one face at a time.
- Secrets (Atlas URI, AWS keys) come from a git-ignored `.env`, never from the repo.
- Model files reach the face container by image build or a volume ([0001](0001-python-face-service.md)).

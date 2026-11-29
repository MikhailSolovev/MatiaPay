# 0012: Railway hosts the services for the MVP

- **Status:** superseded by [0024](0024-everything-runs-locally.md)
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

The MVP needs the backend and the face service running where the iPhone apps can reach them. Both are stateless containers ([0006](0006-stateless-services.md)) built from Dockerfiles ([0004](0004-docker-compose-local-run.md)); the databases are already cloud services ([0005](0005-cloud-mongo-and-s3.md), [0010](0010-temporal-with-postgres.md)).

## Decision

Railway runs the services, at least for the MVP. Each one is a Railway service built from its Dockerfile in this repo.

## Consequences

- Railway builds from the repo root, because the images need `app/proto` ([0009](0009-generated-code-in-proto.md)). Each service leaves the root directory empty and sets the variable `RAILWAY_DOCKERFILE_PATH`, e.g. `/app/backend/face/Dockerfile`. `railway.toml` / `railway.json` are deprecated (Railway stops reading them on 2027-01-01) and are not used.
- Railway has no host folder to mount, so the face image downloads its models at build, with pinned checksums ([0001](0001-python-face-service.md)). Local Compose runs the same image.
- The face service gets no public domain: it has no authentication. The backend calls it over the private network at `face.railway.internal:50051`. It listens on `[::]`, because that network uses IPv4 and IPv6.
- Region: EU West (Amsterdam), to stay in the EU with Atlas, S3 and RDS.
- The face service uses about 0.4 GB of memory idle and 0.6 GB under requests (measured in the local container). That is over the Free plan's 0.5 GB per service, so the Hobby plan is the minimum. Memory is billed at $10 per GB a month.
- Railway health checks are HTTP only, so the gRPC face service has none: a new deployment takes traffic as soon as its container starts.
- Checked against [compliance](../../../product/compliance/biometric-privacy-and-risk.md): face images pass through Railway's servers in memory and nothing is stored there. Railway still becomes a processor of biometric data, so it carries **test data only** until legal confirms it for the launch region, the same rule as Atlas M0 in 0005.

# 0023: Local runs use a local MongoDB and a local S3, the cloud ones are for Railway

- **Status:** accepted; nothing is deployed since [0024](0024-everything-runs-locally.md), so Atlas and AWS S3 are not used at all
- **Date:** 2026-11-29
- **Deciders:** product owner

## Context

[0005](0005-cloud-mongo-and-s3.md) pointed local runs at the Atlas cluster. With the deploy to Railway ([0012](0012-railway-for-mvp-deploy.md)) that cluster becomes the database of the deployed services: a local run would read and write the same customers, cards and face templates. The S3 bucket would be shared the same way once the core stores images.

## Options considered

1. Keep one Atlas cluster and one S3 bucket for local runs and Railway (0005).
2. A local MongoDB and a local S3 for local runs; Atlas and AWS S3 only for the services on Railway.

## Decision

Option 2, for MongoDB and S3. The rest of 0005 stands for the deployed services.

## Consequences

- `task core:run` uses the container the tests already use ([0016](0016-how-we-write-tests.md)): `mongodb/mongodb-atlas-local` on `127.0.0.1:27018`, database `matiapay`. Each test has its own database there, so tests and local data do not meet. `config.local.yaml` holds the connection string: it has no password.
- `task up` starts its own `mongo` service from the same image. It has no volume: `task down` drops the data.
- The Atlas connection string is only a variable of the `core` service on Railway. It is in no local `.env`.
- The core does not use S3 yet ([0018](0018-customer-rpcs-before-sign-in-and-s3.md)), so no S3 container exists. When it does, local runs and tests get an S3-compatible container in Compose, picked then, and the keys of the real bucket are variables on Railway only.
- The local image has `$vectorSearch`, so the `face_vector` index works as on Atlas. A difference between the image and Atlas shows only after a deploy.
- Checked against [compliance](../../../product/compliance/biometric-privacy-and-risk.md): face templates of local runs stay on the developer's machine and never reach the shared cluster; images will follow the same rule. Still **test data only**, like Atlas M0 in 0005.

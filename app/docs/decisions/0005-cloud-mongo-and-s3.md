# 0005: MongoDB Atlas free tier and AWS S3, also for local runs

- **Status:** accepted; local runs use a local MongoDB and a local S3 since [0023](0023-local-databases-for-local-runs.md), Atlas and AWS S3 are for the deployed services, and nothing is deployed since [0024](0024-everything-runs-locally.md)
- **Date:** 2026-11-27
- **Deciders:** product owner

## Context

We need MongoDB with `$vectorSearch` and S3 for enrolment photos and payment evidence. Running them locally would mean extra containers and drift from the real setup.

## Options considered

1. Local containers (`mongodb-atlas-local`, MinIO).
2. Cloud from day one: Atlas free tier (M0) cluster and an S3 bucket on the AWS free tier.

## Decision

Option 2. Local services connect to Atlas M0 and S3 over the internet.

## Consequences

- Checked against [compliance](../../../product/compliance/biometric-privacy-and-risk.md): M0 has no private endpoints or backups, so it holds **test data only** (team members who consented, synthetic images). Real customer face data needs a paid cluster with a private network.
- Pick an EU region for both (JCC is in Cyprus, GDPR).
- S3 bucket is private with SSE-KMS; the AWS-managed `aws/s3` key avoids the monthly fee of a customer key.
- M0 limits the number of search indexes and storage; enough for the `face_templates` vector index during the MVP.
- Free tiers have limits and expiry: watch the AWS bill and the account's free-tier terms.

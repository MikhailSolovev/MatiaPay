# 0010: Temporal for long-running flows, PostgreSQL as its database

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

Payment and enrolment wait for outside events with time limits: the JCC `bindingCreated` and payment callbacks, the payer confirming on their own phone, 3-D Secure, manual review. JCC calls must never be retried blindly; after a timeout we check the order status. Deleting face data must finish across MongoDB, S3 and JCC. Hand-written timers, retries and callback matching are where the bugs would be.

## Options considered

1. Own state machine: a `status` field in MongoDB, conditional updates, retry jobs.
2. Temporal (Go SDK) with Cassandra, plus Elasticsearch or PostgreSQL for visibility (Cassandra stopped being a visibility store in Temporal Server v1.24).
3. Temporal (Go SDK) with PostgreSQL for both its data and visibility.

## Decision

Option 3. Workers run inside the Go backend ([0003](0003-go-backend-orchestrator.md)). One PostgreSQL 16 instance on Amazon RDS, on the AWS free tier in the same account and EU region as S3 ([0005](0005-cloud-mongo-and-s3.md)), holds Temporal's two databases: `temporal` (workflow state) and `temporal_visibility` (listing and search).

| Flow | In Temporal | Stays in the gRPC handler |
|---|---|---|
| Checkout | After the face decision: JCC charge, wait for `ConfirmPayment` or the 3-D Secure callback (signals), timeout to declined, order status check after a timeout, refunds | App Attest check, one-time nonce, face analysis, vector search, decision: they answer within seconds and are never retried |
| Enrolment | One workflow per customer; each call is a workflow update whose validator rejects steps out of order; waits for `bindingCreated` and manual review | ID and face checks |
| Account | `DeleteFaceData`, `RemoveCard`: deletion that must finish everywhere | — |
| Batch | Re-embedding on a model switch | — |

## Consequences

- **No biometric data in workflows.** Temporal stores every input and result in its history (and caps a payload at 2 MB). Frames, templates and ID images go to S3 or MongoDB first; workflows carry ids only. A payload codec encrypts what is left (names, amounts) so PostgreSQL never holds it in plain form.
- **One more stateful store** than [0006](0006-stateless-services.md) had: PostgreSQL, used only by Temporal. Business data stays in MongoDB. The backend and its workers stay stateless.
- **Local runs:** Temporal server and its UI run as containers in Docker Compose ([0004](0004-docker-compose-local-run.md)) and connect to RDS over the internet, the way the backend connects to Atlas and S3. Temporal's schema is set up once per database with `temporal-sql-tool`. Temporal tests PostgreSQL 13–16, hence 16.
- **RDS free tier limits:** a micro instance (about 1 GB memory, single AZ) allows only about 80 connections. Temporal opens a connection pool per store and service, so its SQL `maxConns` is capped to keep the total under that. Free-tier hours, storage and expiry depend on the account's terms: watch the bill. Before real customers, move to a bigger Multi-AZ instance.
- **RDS is reachable from the internet** for local runs: the security group allows only our IPs, TLS is required, storage is encrypted.
- **Latency:** every workflow step writes to RDS, so a local Temporal server far from the AWS region makes steps slower. Measure it against the ~3 s checkout wait below.
- **Fast replies to the merchant:** the handler starts the payment workflow with Update-with-Start and waits about 3 s; if the charge is not done, it returns and the app polls `GetPayment`. The contract will likely need `PAYMENT_STATUS_PROCESSING`.
- **Workflow code must be deterministic** (no clock, randomness or I/O outside activities), and changes to running workflows need versioning.

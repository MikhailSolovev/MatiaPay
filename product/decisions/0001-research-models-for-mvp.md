# 0001: Use research-only face models for the MVP

- **Status:** accepted
- **Date:** 2026-11-27
- **Deciders:** product owner

## Context

The most accurate open face models (InsightFace SCRFD detector and ArcFace `w600k_r50` from `buffalo_l`) are free for non-commercial research only. Commercially clean alternatives (YuNet + AuraFace) are a few points less accurate, which means more false rejects at the till and a rougher checkout. For the MVP, accuracy and a smooth experience matter more than licence cleanliness. See [research](../discovery/face-payment-tech-research.md).

## Options considered

1. Commercially clean from day one: YuNet + AuraFace.
2. Research models for the MVP, swap or license before real customers pay.
3. Paid InsightFace licence now.

## Decision

Option 2. The MVP uses SCRFD + ArcFace (research licence), MiniFAS liveness, MediaPipe gestures and MongoDB `$vectorSearch`.

## Consequences

- **Hard gate:** before the first payment by a real (non-test) customer, either buy an InsightFace commercial licence or switch to YuNet + AuraFace.
- **Templates are model-specific:** a model switch invalidates every stored template. We keep each user's enrolment photo in S3 (private, SSE-KMS, consent covers photo storage) and re-compute templates with a batch job, so users do not re-enrol.
- Accuracy numbers from the MVP will be better than what AuraFace gives; re-measure after a switch.

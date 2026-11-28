# 0001: One Python service runs all face models

- **Status:** accepted
- **Date:** 2026-11-27
- **Deciders:** product owner

## Context

Product [decision 0001](../../../product/decisions/0001-research-models-for-mvp.md) picked InsightFace SCRFD (`det_10g`) + ArcFace (`w600k_r50`) from `buffalo_l`, and MiniFAS (Silent-Face-Anti-Spoofing) for passive liveness. The `insightface` Python package already does SCRFD decoding (anchors, NMS), 5-point alignment and model download. Doing the same in Go means porting all of that by hand.

## Options considered

1. Python service using the `insightface` package and ONNX Runtime.
2. Go only, with `onnxruntime_go`, porting SCRFD decoding and alignment.

## Decision

Option 1. A Python service in `app/face/` runs detection, alignment, liveness and embedding, and returns faces, scores and the 512-d embedding. It makes no payment decision.

## Consequences

- Models run on CPU through ONNX Runtime. MiniFAS uses its ONNX export, so the image has no PyTorch.
- Model files are not committed (size, research-only licence). They are downloaded at image build or mounted as a volume.
- Thresholds, the multi-face rule and matching live in the Go backend ([0003](0003-go-backend-orchestrator.md)), so a model swap changes only this service.
- Every response carries the model name, which is stored with each template for the re-embed job.

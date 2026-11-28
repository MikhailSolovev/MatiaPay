# 0007: Generate gRPC code with Buf

- **Status:** accepted; where generated code lives is superseded by [0009](0009-generated-code-in-proto.md)
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

[0002](0002-grpc-and-proto-contracts.md) puts all contracts in `app/proto/` and needs Swift, Go and Python code from them. Protobuf message types and gRPC server/client stubs come from per-language plugins; something has to run them with pinned versions.

## Options considered

1. `protoc` with locally installed plugins, run by a script.
2. Buf CLI (<https://buf.build/>): `buf generate` with remote plugins pinned in config, plus `buf lint` and `buf breaking`.

## Decision

Option 2. `app/proto/` holds `buf.yaml` (module, lint and breaking rules) and `buf.gen.yaml` (plugins and output paths). Remote plugins, each pinned to a version:

| Consumer | Messages | gRPC stubs |
|---|---|---|
| Go backend | `buf.build/protocolbuffers/go` | `buf.build/grpc/go` |
| iOS app | `buf.build/apple/swift` | `buf.build/grpc/swift-protobuf` (grpc-swift 2) |
| Python face service | `buf.build/protocolbuffers/python` | `buf.build/grpc/python` |

## Consequences

- Nothing to install but `buf`: no `protoc`, no local plugins.
- `buf lint` keeps contracts consistent; `buf breaking` against `main` catches changes that would break an installed iOS app.
- Remote plugins run on Buf's servers: `buf generate` needs the internet and sends the `.proto` files (contracts only, no data) to buf.build. If that becomes a problem, switch `buf.gen.yaml` to local plugins; the rest stays.
- Generated code is committed next to each consumer, so Docker builds and Xcode need no `buf`. Regenerate after every `.proto` change.
- Plugin versions must match the runtime libraries each consumer uses (grpc-go, grpc-swift 2, grpcio).

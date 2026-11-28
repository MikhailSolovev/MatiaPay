# 0009: Generated code lives in `app/proto/gen/`, apps import it from there

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

[0007](0007-buf-code-generation.md) put generated code next to each consumer. With three consumers that scatters generated files across the repo and mixes them with hand-written code.

## Options considered

1. Generated code next to each consumer (`app/backend/gen`, `app/face/gen`, the iOS project).
2. All generated code in `app/proto/gen/<language>/`, each app imports it as a package.

## Decision

Option 2. Supersedes the "committed next to each consumer" consequence of 0007; everything else in 0007 stands.

| Consumer | Generated into | How the app imports it |
|---|---|---|
| Go backend | `app/proto/gen/go` | Go module `github.com/MikhailSolovev/MatiaPay/app/proto` (`go.mod` in `app/proto`); the backend's `go.mod` has `replace github.com/MikhailSolovev/MatiaPay/app/proto => ../proto` |
| iOS apps | `app/proto/gen/swift` | Swift package `MatiaPayProto` (`Package.swift` in `app/proto`), added in Xcode as a local package; code is generated `public` |
| Python face service | `app/proto/gen/python` | `app/proto/gen/python` on `PYTHONPATH` |

## Consequences

- Generated code is still committed; `task proto:gen` rewrites only `app/proto/gen/`. `go.mod` and `Package.swift` sit outside `gen/` because Buf's `clean` empties it.
- Runtime versions follow the plugins: `Package.swift` pins swift-protobuf 1.41.0 and grpc-swift-protobuf 2.5.0 exactly; Python needs protobuf ≥ 7.36.2 and grpcio; Go gets grpc and protobuf through the proto module.
- Docker builds of the backend and the face service need `app/proto` in their build context, so the context is the repo root (or `app/`), not the service folder.

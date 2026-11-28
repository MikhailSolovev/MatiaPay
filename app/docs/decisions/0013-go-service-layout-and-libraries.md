# 0013: Go service layout and libraries

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

The core backend ([0003](0003-go-backend-orchestrator.md)) will grow handlers, a decision engine, MongoDB and S3 access, and clients for the face service and JCC. Each needs a fixed place before the first one is written. One Go process serves both iPhone apps; the merchant and the customer app each have their own gRPC services.

## Decision

The Go service lives in `app/backend/core/`, next to the face service in `app/backend/face/`, in a layered layout the product owner already uses in other Go services, built on open-source libraries only.

| Path under `app/backend/core/` | What lives there |
|---|---|
| `cmd/core/` | Entry point: `app.NewApp().Run()`, nothing else |
| `internal/app/` | Fx wiring (`DependenciesGraph`) and the modules that own a lifecycle: gRPC server, logger |
| `internal/config/`, `config/` | Config struct and loader; the YAML file for local runs |
| `internal/grpc/<app>/<area>/v1/` | gRPC handlers and proto ↔ domain converters, one package per contract package, e.g. `merchant/payments/v1` |
| `internal/domain/` | Business entities and errors |
| `internal/services/` | Business logic |
| `internal/repositories/` | MongoDB and S3 access |
| `internal/dependencies/` | Clients of other services: face, JCC |
| `build/core/` | Dockerfile |
| `test/cases/` | Tests that start the whole service and call it over gRPC |

Libraries: Uber Fx for dependency injection, `log/slog` for logs, go-grpc-middleware v2 for interceptors, caarlos0/env with YAML and go-playground/validator for config, testify for tests, golangci-lint for linting.

## Consequences

- A folder appears with its first file: `domain`, `services`, `repositories` and `dependencies` do not exist yet.
- Rules that come with the layout: a constructor is named `New`; an interface is declared in the package that uses it; a handler package registers itself through `grpc.AsRegistrar` in `internal/app/app.go`; a test of the whole service starts from `DependenciesGraph` and replaces only the parts it needs.
- Config comes from the YAML file named by `CONFIG_PATH` for local runs; environment variables override it and are the only source in a container ([0012](0012-railway-for-mvp-deploy.md)).
- The access log has one line per call with method, code and duration, never the payload: requests carry face images.
- Requests are validated against the rules in the contracts ([0014](0014-protovalidate-for-request-validation.md)).
- Not wired yet: metrics, tracing, an HTTP health endpoint for Railway.

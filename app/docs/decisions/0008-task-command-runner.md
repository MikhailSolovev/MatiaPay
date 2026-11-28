# 0008: Task as the command runner

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

Day-to-day work means remembering several commands: `buf generate`, `buf lint`, `buf breaking` ([0007](0007-buf-code-generation.md)), `docker compose up/down` ([0004](0004-docker-compose-local-run.md)), tests in Go and Python. We want one short, discoverable entry point.

## Options considered

1. Make.
2. Task (<https://taskfile.dev/>): YAML `Taskfile.yml`, one Go binary.
3. Shell scripts per folder.

## Decision

Option 2. A `Taskfile.yml` (schema version 3) at the repo root is the entry point; `task --list` shows every command. Folders with many commands of their own (`app/backend/`, `app/face/`, `app/proto/`) get their own `Taskfile.yml`, pulled into the root with `includes` (e.g. `task proto:gen`, `task backend:test`).

## Consequences

- Every developer needs the `task` binary (`brew install go-task`); CI too.
- Each task has a `desc`, so `task --list` stays the documentation of what can be run.
- Tasks call the real tools (`buf`, `docker compose`, `go`, `pytest`); no logic lives only in the Taskfile, so a command can always be run by hand.

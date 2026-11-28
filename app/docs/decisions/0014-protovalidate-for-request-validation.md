# 0014: Protovalidate rules in the contracts validate every request

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

Every RPC needs the same first checks: a required field is set, an amount is positive, a list has the right number of items. Written by hand they would be repeated in Go and in Python, and the iOS developers could not see them in the contract ([0002](0002-grpc-and-proto-contracts.md)).

## Options considered

1. Hand-written checks in each handler.
2. [Protovalidate](https://protovalidate.com): rules as annotations in the `.proto` files, checked by one interceptor per server.

## Decision

Option 2. The contracts in `app/proto/` carry `buf.validate` rules, and both servers check them before a handler runs: the Go core with the go-grpc-middleware `protovalidate` interceptor, the Python face service with a small interceptor around `protovalidate.validate`. A request that breaks a rule gets `INVALID_ARGUMENT` with the field and the rule in the message.

## Consequences

- `buf.yaml` depends on `buf.build/bufbuild/protovalidate`, pinned in `buf.lock`. `buf lint` also checks that the rules are valid and that their CEL expressions compile.
- What goes into a rule: the shape of one request, such as required fields, ranges, list sizes, enum values, and relations between fields of the same message in CEL (a depth map's `data` size against `width * height`). What stays in the handler: anything that needs state or another service, such as "this payment exists", the order of enrolment steps, or a JPEG that does not decode.
- Only requests are validated, not responses.
- `PaymentEvidence` travels as bytes inside `SubmitPaymentEvidenceRequest`, so the interceptor does not see it. The handler must validate it after decoding.
- Generated code: Go imports the rule definitions from Buf's generated module (`buf.build/gen/go/bufbuild/protovalidate/...`), so managed mode keeps that module's `go_package`. Python gets `buf/validate/validate_pb2.py` generated into `app/proto/gen/python`. Swift leaves the rule definitions out (`exclude_types`): the apps do not validate.
- Adding or tightening a rule can reject requests an older app still sends. `buf breaking` does not see rule changes, so they need the same care as a breaking contract change.
- The Python runtime is a native extension with wheels for Linux and macOS; the face image installs it with pip like the other packages.
- An IDE needs to be told where the rule definitions are. In GoLand, add Buf's cache folder of the pinned commit as a Protocol Buffers import path; it changes when `buf dep update` moves the pin.

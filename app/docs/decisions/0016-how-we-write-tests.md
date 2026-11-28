# 0016: How we write tests

- **Status:** accepted
- **Date:** 2026-11-28
- **Deciders:** product owner

## Context

The core backend ([0013](0013-go-service-layout-and-libraries.md)) got its first logic with the merchant RPCs ([0015](0015-merchant-rpcs-before-sign-in-and-acquirer.md)). Tests written without rules drift: each author mocks at a different layer and hides the steps of a test in helpers, so nobody can tell from a test what the service does for a user.

## Decision

Two kinds of tests, each with its own job.

### Isolation tests: the whole service, as a user meets it

They live in `app/backend/core/test/` and are the main proof that a feature works.

| Rule | How |
|---|---|
| **User scenarios** | A test drives the service through its gRPC API, as the app would: register a device, start a payment, send evidence. It checks what the user gets back, and what the service must leave behind (a decision record) |
| **Given-When-Then** | Every test body has the three parts, each opened by a comment that starts with the word: `// Given a merchant with a registered iPhone.`, `// When the app sends the evidence.`, `// Then the payment is declined.` Further steps start with `// And`. A table test has them inside its loop |
| **One base suite** | `test/base/suite.go` holds a testify suite that every test embeds. `BeforeTest` builds fresh mocks, the config and the Fx graph (`app.DependenciesGraph()` with `fx.Decorate` for each replaced part), starts the service on a free port and makes the gRPC clients; `AfterTest` drops the database and stops it. `test/base/asserts.go` has `RequireProtoEQ` |
| **One suite per feature** | `test/cases/<service>/<feature>_test.go`, e.g. `merchant/submit_payment_evidence_test.go` with `SubmitPaymentEvidenceTestSuite` and `TestSubmitPaymentEvidenceSuite` |
| **No helpers** | A test spells out its own steps, even when that repeats code. No shared methods or builders that hide what happens: a reader must not have to open another file to follow a scenario |
| **Mock only outer dependencies** | Never a layer of our own code. A client of another service lives in `internal/dependencies/<name>/`: `interfaces.go` with an `ExternalClient` (the gRPC or HTTP client it calls), `client.go` with `New` and `NewExternalClient`, `error.go` mapping the other side's errors to ours, `mocks/ExternalClient.go`. A test replaces the `ExternalClient` alone, so the adapter runs for real. Today: the face service and JCC. For App Attest only Apple's root CA is replaced, by a test CA that issues the devices' keys |
| **Mocks come from mockery** | `.mockery.yml`, `task core:mocks`. An expectation is set per case with `.Once()`. Arguments are matched for what they are: a proto with `proto.Equal`, an HTTP call by its address and form. A call that was not expected fails the test, and so does an expected one that never came |
| **Real MongoDB** | A local container, `mongodb/mongodb-atlas-local` on `127.0.0.1:27018` (`task core:mongo`, started by `task core:test`), so indexes and `$vectorSearch` are really run. Each test has its own database. This is an exception to [0005](0005-cloud-mongo-and-s3.md) for tests only: they must not depend on the internet or touch the shared cluster |
| **A deadline per test** | The suite's `Ctx` ends after 10 s, so a call the service never answers fails the test instead of hanging it |

A state that no call leads to yet (a paid payment, an enrolled customer, an expired challenge) is set straight in the database in the Given part, with a comment that says so. It goes away when the API can reach that state.

### Unit tests: one piece of logic

They sit next to the code, for logic with many cases that would be slow or noisy to reach through the API: the decision thresholds, the App Attest checks, a dependency's adapter against its `ExternalClient` mock, the config loader. They are table tests, also written Given-When-Then when they have more than one step.

### Both

- Compare whole values, not field by field: one `require.Equal` on a struct, `RequireProtoEQ` (`cmp.Diff` with `protocmp`) on a proto.
- A check against a real outside system is never part of `task core:test`. It is its own task and says what it leaves behind: `task core:sandbox` calls JCC's test gateway and creates an order there.

## Consequences

- A feature is done when its scenarios are in `test/cases`. Unit tests alone are not enough.
- Tests are longer, because steps are repeated instead of hidden. That is the price of reading one test and knowing what the user does and gets.
- Adding a dependency on another service means adding its package in `internal/dependencies/`, its `ExternalClient` to `.mockery.yml`, and its mock to `test/base/suite.go`.
- Docker must run for `task core:test`. The first run downloads the MongoDB image, about 1.4 GB.
- The face service's own tests (Python) are outside this decision.

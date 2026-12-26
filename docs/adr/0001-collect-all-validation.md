# ADR 0001: Validation collects all issues instead of throwing

## Status
Accepted.

## Context
Submission validation runs against developer-provided metadata. The naive
Swift shape is a throwing initializer or a `validate() throws` that stops
at the first problem.

## Decision
Validators return `[ValidationIssue]` — every problem, each with severity,
a stable machine-readable code, and a field path. Models are constructible
in invalid states on purpose, so an invalid submission can be represented,
inspected, and reported.

## Consequences
- Developers fix everything in one round trip instead of playing
  whack-a-mole across resubmissions.
- Issue codes become a public contract: they can be localized, linked to
  guidance, and asserted in tests without matching prose.
- Callers must check severity; `isPublishable` exists so the common case
  stays one line.

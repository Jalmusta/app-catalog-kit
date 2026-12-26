# Contributing

Thanks for looking. This project values the same things it implements:
determinism, explainability, and tests for behaviour that is easy to get
subtly wrong.

## Ground rules

- **Every behaviour change ships with a test** that fails without it.
- **Determinism is a feature.** New sorts need total orders; new scoring
  needs a component breakdown or an explanation.
- **No new dependencies.** Foundation only, by design (see README).
- **Validation issue codes are a public contract.** Adding one is fine;
  renaming one is a breaking change.
- Significant design changes get an ADR in `docs/adr/` — context,
  decision, consequences, one page.

## Workflow

```bash
swift build
swift test
swift run catalogctl search Examples/catalog.json "focu"
```

Keep pull requests scoped to one engine where possible; the module
boundaries exist so changes stay reviewable.

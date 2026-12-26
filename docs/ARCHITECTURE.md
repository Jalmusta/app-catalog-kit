# Architecture

## Module boundaries

`CatalogCore` owns the domain vocabulary — listings, localized metadata,
versions, categories — plus the two operations every other engine needs:
submission validation and locale resolution. The four engines
(`SearchEngine`, `RankingEngine`, `ReviewIntegrity`, `PrivacyLabels`)
depend on the core and never on each other.

That boundary is deliberate. In a real storefront these are separate
services owned by separate teams, and the failure mode to avoid is a
ranking tweak silently changing search behaviour through a shared helper.
Here the compiler enforces what an org chart would.

`AppCatalogKit` is an umbrella re-export for small consumers;
`catalogctl` is a thin shell proving the engines work outside a service.

## Data flow

```
developer submission ──► ListingValidator ──► publishable listing
                                                    │
              ┌─────────────────────────────────────┤
              ▼                                     ▼
      SearchIndex (per locale)              PrivacyDeclaration
      metadata resolved at build            ──► PrivacyValidator
      time via MetadataResolver             ──► PrivacyLabel.derive
                                            ──► PrivacyDiff (per version)

install/rating signals ──► ChartRanker ──► ranked chart + components
                       └─► BurstDetector ──► human-review queue

reviews ──► RatingAggregator (verified weight × recency decay)
        └─► DuplicateDetector (shingles) ──► ModerationQueue priority
```

## Cross-cutting decisions

- **Determinism.** Every sort has a total order (score, then stable id).
  Floating-point summation order is fixed by sorting expansions before
  accumulating. Two runs over the same inputs produce identical output,
  which is what makes chart positions auditable after the fact.
- **Explainability.** `SearchHit.explanation` and `RankedApp.components`
  decompose every score. When a developer asks "why am I #14?", the
  answer is data, not a shrug.
- **Collect-all validation.** Validators return `[ValidationIssue]`
  instead of throwing. Issue codes are stable strings (`keywords.tooLong`,
  `privacy.consentPromptMissing`) so clients can localize and deep-link
  to guidance.
- **Signals, not verdicts.** Integrity detectors output scores and
  reasons for human review. Automatic demotion on a statistical signal
  punishes exactly the apps a storefront just featured.
- **Wire formats are explicit.** `PriceTier` and identity types have
  hand-written `Codable` conformances; synthesized enum encoding is
  neither stable nor readable in a submission payload.

## Scaling notes

The in-memory index targets catalogs up to ~100k listings per locale.
Beyond that, the same scoring model ports to a segmented index
(per-category shards, merged top-k) without changing result semantics —
the explanation and determinism contracts are the parts worth preserving,
and both survive sharding because scores are computed per document.

Typo expansion scans the vocabulary with a bounded edit distance; the
length pre-filter rejects most candidates before any DP work. A
deletion-neighbourhood (SymSpell-style) index is the known next step if
vocabulary size makes the scan the bottleneck.

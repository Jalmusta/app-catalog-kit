# ADR 0002: One tokenizer for index and query; conservative term expansion

## Status
Accepted.

## Context
Storefront search is mostly navigational: users type a half-remembered
app name, often with typos, sometimes in a different script than the
listing. Two classic failure modes: (1) index-time and query-time
normalization diverge (diacritics folded on one side only), making
correctly-spelled queries miss; (2) aggressive typo correction rewrites
valid terms into neighbours and returns confident nonsense.

## Decision
- A single `Tokenizer` normalizes both indexed text and queries:
  case/diacritic folding, split on non-alphanumerics. No stemming —
  stemming Arabic or CJK with Latin rules destroys precision, and
  navigational search rarely needs it.
- Prefix expansion applies to the **last** query term only (type-ahead
  semantics), discounted to 0.6.
- Typo expansion runs only when the exact term is **absent** from the
  vocabulary, with an edit budget by term length (0 under 4 chars, 1 for
  4–7, 2 beyond), discounted 0.5 per edit.
- Field weights (name 8, subtitle 4, keywords 3, developer 2,
  description 1) multiply BM25; every hit explains itself.

## Consequences
- "cafe" and "café" are the same query by construction.
- A correctly-spelled term is never "corrected".
- Expansion order is sorted before scoring so floating-point sums are
  reproducible.

# Changelog

All notable changes to this project are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/);
versioning follows [Semantic Versioning](https://semver.org/).

## [0.1.0] - 2026-12-26

### Added
- `CatalogCore`: listing model, collect-all submission validation with
  stable issue codes, UTF-8 keyword budget, localization fallback chain.
- `SearchEngine`: inverted index with BM25, field weights, last-term
  prefix matching, length-budgeted typo tolerance, score explanations.
- `RankingEngine`: chart ranking over decayed velocity, Bayesian rating,
  retention, and freshness; install-burst detection for human review.
- `ReviewIntegrity`: verified/recency-weighted rating aggregation,
  Wilson helpfulness ordering, shingle-based near-duplicate detection,
  moderation prioritization.
- `PrivacyLabels`: declaration validation, nutrition-label derivation,
  privacy expansion diffs between versions.
- `catalogctl` CLI: `validate`, `search`, `chart`, `privacy`.
- Architecture doc and three ADRs.

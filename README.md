<div align="center">

# AppCatalogKit

**The platform layer behind an app storefront — catalog, search, charts, reviews, and privacy labels — as a dependency-free Swift package.**

[![Swift](https://img.shields.io/badge/Swift-6.0-orange?logo=swift&logoColor=white)](https://swift.org)
[![Swift Package Manager](https://img.shields.io/badge/SPM-compatible-brightgreen)](https://swift.org/package-manager)
[![Tests](https://img.shields.io/badge/tests-40%20passing-brightgreen)](#testing)
[![Dependencies](https://img.shields.io/badge/dependencies-none-blue)](#design-principles)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

[Engines](#the-five-engines) · [Quick start](#quick-start) · [Architecture](#architecture) · [Testing](#testing) · [Roadmap](#roadmap) · [Author](#author)

</div>

An app store looks like a grid of icons. Underneath it is a set of hard,
quiet problems: metadata that must validate identically for every
developer, search that must forgive typos without returning nonsense,
charts that must not be gameable by two 5-star ratings, reviews that must
resist farms, and privacy labels that must never disagree with what a
developer declared. AppCatalogKit implements those five engines the way a
storefront platform team would: deterministic, explainable, and tested.

> Independent open-source project. Not affiliated with Apple or any app
> store operator. Taxonomies are modelled on publicly documented
> storefront concepts so the engineering problems are realistic.

## The five engines

| Module | Problem it solves | The detail that matters |
|---|---|---|
| `CatalogCore` | Listing model + submission validation + localization fallback | Validation reports **every** issue in one pass with stable machine-readable codes; the keyword budget is enforced in **UTF-8 bytes**, which is where non-Latin localizations break first |
| `SearchEngine` | Inverted index, BM25, field weights, prefix + typo tolerance | Index-time and query-time normalization are the **same function**, so "café"/"cafe" can never diverge; every hit carries a **score explanation** |
| `RankingEngine` | Chart ranking from installs, ratings, retention, freshness | **Bayesian rating shrinkage** (2×5★ never beats 10k×4.8★), decayed install velocity, min-max normalized components, burst detection that flags for human review instead of auto-demoting |
| `ReviewIntegrity` | Rating aggregation, helpful ordering, duplicate detection, moderation priority | Verified installs weigh more, old reviews decay, **Wilson lower bound** for helpfulness, shingle/Jaccard near-duplicate detection for copy-paste review farms |
| `PrivacyLabels` | Privacy declaration validation, label derivation, version diffing | Label derivation is pure and total — a category lands in exactly one section, most severe first; **privacy expansion diffs** surface new tracking between versions |

Plus `catalogctl`, a CLI over the same engines for submission pre-flight
checks and relevance debugging outside a running service.

## Quick start

```swift
import AppCatalogKit

let index = SearchIndex(listings: catalog, locale: "ar-EG")
let hits = index.search("تركيز", filters: SearchFilters(freeOnly: true))
for hit in hits {
    print(hit.listing.id, hit.score)
    // Why did this rank here? Ask the explanation, don't guess.
    for match in hit.explanation.matches {
        print("  \(match.queryTerm) → \(match.matchedTerm) in \(match.field) (+\(match.contribution))")
    }
}

let chart = ChartRanker().rank(signals, limit: 100)
let issues = ListingValidator.validate(submission)   // all problems, one pass
let label = PrivacyLabel.derive(from: declaration)   // can never disagree with the declaration
let diff = PrivacyDiff.between(oldDeclaration, newDeclaration)
if diff.isExpansion { /* route to privacy review */ }
```

```bash
swift run catalogctl validate Examples/catalog.json
swift run catalogctl search Examples/catalog.json "focu"          # type-ahead prefix
swift run catalogctl search Examples/catalog.json "cafe"          # diacritic folding
swift run catalogctl chart Examples/signals.json
swift run catalogctl privacy Examples/privacy.json
```

## Design principles

1. **Deterministic everything.** Same inputs → same outputs, byte for
   byte. Ties break on stable ids, never on dictionary order or arrival
   order. Pagination, A/B analysis, and developer disputes all depend on it.
2. **Explainable scores.** Search hits and chart entries carry their
   component breakdowns. Relevance debugging without an explanation
   surface is guesswork.
3. **Validate by collecting, not throwing.** A developer fixing a
   submission gets the complete issue list in one round trip, with codes
   stable enough to localize against.
4. **Flag, don't auto-punish.** Burst detection and duplicate detection
   produce review signals. A featuring and a bot farm have the same
   silhouette; only a human should tell them apart.
5. **No dependencies.** Foundation only. The engines embed in a server,
   a CLI, or an app without dragging a dependency tree behind them.
6. **Value types, `Sendable` throughout.** Indexes and rankers are safe
   to share across concurrency domains; there is no hidden mutable state.

## Architecture

```mermaid
flowchart TD
    subgraph Core["CatalogCore"]
        Models["AppListing · LocalizedMetadata<br/>AppVersion · PriceTier"]
        Validator["ListingValidator<br/>(collect-all-issues)"]
        Resolver["MetadataResolver<br/>(locale fallback chain)"]
    end
    Search["SearchEngine<br/>inverted index · BM25<br/>prefix · typo tolerance"]
    Ranking["RankingEngine<br/>velocity decay · Bayesian rating<br/>burst detection"]
    Reviews["ReviewIntegrity<br/>weighted aggregation · Wilson<br/>shingle duplicates"]
    Privacy["PrivacyLabels<br/>declaration validation<br/>label derivation · diffs"]
    CLI["catalogctl"]
    Umbrella["AppCatalogKit (umbrella)"]

    Search --> Core
    Ranking --> Core
    Reviews --> Core
    Privacy --> Core
    CLI --> Search
    CLI --> Ranking
    CLI --> Privacy
    Umbrella --> Search
    Umbrella --> Ranking
    Umbrella --> Reviews
    Umbrella --> Privacy
```

Each engine depends only on `CatalogCore`, never on a sibling engine —
search does not know how charts work, and privacy validation cannot be
broken by a ranking change. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
and the decision records in [docs/adr/](docs/adr/).

## Testing

```bash
swift test
```

40 tests cover the behaviours that are easy to get subtly wrong:
UTF-8 keyword budgets, localization fallback order, prefix-only-on-last-term,
typo budgets by term length, Bayesian shrinkage, velocity half-life,
permutation-invariant chart order, Wilson ordering, near-duplicate
thresholds, label section exclusivity, and privacy expansion diffs.

## Roadmap

- [ ] Incremental index updates (add/remove without rebuild)
- [ ] Stemming for Latin-script locales behind a protocol
- [ ] Chart snapshots with rank-movement deltas
- [ ] Review language detection for per-locale aggregation
- [ ] Benchmarks target with a generated 100k-listing catalog

## License

MIT — see [LICENSE](LICENSE).

## Author

Built by **Ahmed Farag** — Computer & Telecommunication Engineering student at Mansoura National University, working across Swift/iOS platform engineering, backend systems (Go, Python), and cloud.

| | |
|---|---|
| 🌐 Portfolio | [bashmohandes-ahmedgithubio.vercel.app](https://bashmohandes-ahmedgithubio.vercel.app) |
| 🐙 GitHub | [github.com/bashmohandes-ahmed](https://github.com/bashmohandes-ahmed) |
| 💼 LinkedIn | [linkedin.com/in/ahmed-f-208266329](https://www.linkedin.com/in/ahmed-f-208266329/) |
| 🧩 LeetCode | [leetcode.com/u/bashmohandes-ahmed](https://leetcode.com/u/bashmohandes-ahmed/) |

More platform-style projects: [PulseMesh](https://github.com/bashmohandes-ahmed/pulsemesh) (distributed telemetry), [PayLedger](https://github.com/bashmohandes-ahmed/payledger) (double-entry ledger in Go), [SouqSphere](https://souqsphere.vercel.app) (marketplace), [Farag Hotel](https://bashmohandes-ahmed.github.io/Farag-Hotel/) (hotel platform).

*Open to internships and referrals in platform, backend, and iOS engineering.*

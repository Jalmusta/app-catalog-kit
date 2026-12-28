# Catalog snapshot diffs

`CatalogDiff.between(old:new:)` in `CatalogCore` answers "what
changed since the last catalog snapshot?" at field level, keyed by
`AppID`:

```swift
let diff = CatalogDiff.between(old: yesterday, new: today)
diff.added    // [AppID], sorted
diff.removed  // [AppID], sorted
diff.changed  // [ListingChange] — id + Set<Field>, sorted by id
```

## Why field-level

Consumers treat changes differently: a `version` bump is routine, a
`price` or `ageRating` change may need human review, a `territories`
removal is a distribution decision, and `locales` (a language added
or dropped) is not the same event as `metadata` (copy edited in an
existing language). A single "changed" flag would force every
consumer to re-diff by hand.

Tracked fields: `version`, `price`, `ageRating`, `category`
(primary or secondary), `developerName`, `territories`, `locales`,
`metadata`. When the locale set itself changes, only `locales` is
reported, even though the metadata array also differs.

## Rules worth knowing

- **Deterministic output.** `added`, `removed` and `changed` are
  sorted by bundle identifier, so diffs can be snapshot-tested or
  committed as review artifacts.
- **Duplicate IDs: last wins.** If a snapshot lists the same `AppID`
  twice, the last occurrence is the effective one — the same result
  as applying the snapshot in order into a keyed store.
- **`lastUpdatedAt` is not a change.** It moves on every
  resubmission, including no-op ones; counting it would drown the
  fields reviewers care about.

Typical uses: storefront sync jobs (apply only what changed),
review queues (route price/age-rating changes to humans), and
release notes generated from `changed` where `fields` contains
`.version`.

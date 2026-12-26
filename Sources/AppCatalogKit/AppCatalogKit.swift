// Umbrella module: `import AppCatalogKit` re-exports every engine so
// small consumers take one dependency, while platform services can depend
// on individual modules and keep their binary/link surface minimal.
@_exported import CatalogCore
@_exported import PrivacyLabels
@_exported import RankingEngine
@_exported import ReviewIntegrity
@_exported import SearchEngine

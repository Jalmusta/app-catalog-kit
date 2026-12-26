// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AppCatalogKit",
    platforms: [.macOS(.v13), .iOS(.v16), .tvOS(.v16), .watchOS(.v9)],
    products: [
        .library(name: "AppCatalogKit", targets: ["AppCatalogKit"]),
        .library(name: "CatalogCore", targets: ["CatalogCore"]),
        .library(name: "SearchEngine", targets: ["SearchEngine"]),
        .library(name: "RankingEngine", targets: ["RankingEngine"]),
        .library(name: "ReviewIntegrity", targets: ["ReviewIntegrity"]),
        .library(name: "PrivacyLabels", targets: ["PrivacyLabels"]),
        .executable(name: "catalogctl", targets: ["catalogctl"]),
    ],
    targets: [
        .target(name: "CatalogCore"),
        .target(name: "SearchEngine", dependencies: ["CatalogCore"]),
        .target(name: "RankingEngine", dependencies: ["CatalogCore"]),
        .target(name: "ReviewIntegrity", dependencies: ["CatalogCore"]),
        .target(name: "PrivacyLabels", dependencies: ["CatalogCore"]),
        .target(
            name: "AppCatalogKit",
            dependencies: ["CatalogCore", "SearchEngine", "RankingEngine", "ReviewIntegrity", "PrivacyLabels"]
        ),
        .executableTarget(
            name: "catalogctl",
            dependencies: ["CatalogCore", "SearchEngine", "RankingEngine", "PrivacyLabels"]
        ),
        .testTarget(name: "CatalogCoreTests", dependencies: ["CatalogCore"]),
        .testTarget(name: "SearchEngineTests", dependencies: ["SearchEngine", "CatalogCore"]),
        .testTarget(name: "RankingEngineTests", dependencies: ["RankingEngine", "CatalogCore"]),
        .testTarget(name: "ReviewIntegrityTests", dependencies: ["ReviewIntegrity", "CatalogCore"]),
        .testTarget(name: "PrivacyLabelsTests", dependencies: ["PrivacyLabels", "CatalogCore"]),
    ]
)

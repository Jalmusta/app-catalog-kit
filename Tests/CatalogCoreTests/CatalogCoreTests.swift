import CatalogCore
import XCTest

final class CatalogCoreTests: XCTestCase {
    private func listing(
        id: String = "com.example.focus",
        metadata: [LocalizedMetadata]? = nil,
        primaryLocale: String = "en-US",
        price: PriceTier = .free
    ) -> AppListing {
        AppListing(
            id: AppID(id),
            developerID: DeveloperID("dev-1"),
            developerName: "Example Labs",
            category: .productivity,
            ageRating: .fourPlus,
            price: price,
            version: AppVersion(major: 2, minor: 1, patch: 0),
            primaryLocale: primaryLocale,
            metadata: metadata ?? [
                LocalizedMetadata(
                    locale: "en-US", name: "Focus Timer",
                    subtitle: "Pomodoro sessions",
                    description: "A calm focus timer.",
                    keywords: "concentration,deepwork"
                )
            ],
            firstReleasedAt: Date(timeIntervalSince1970: 1_700_000_000),
            lastUpdatedAt: Date(timeIntervalSince1970: 1_760_000_000)
        )
    }

    func testValidListingIsPublishable() {
        XCTAssertTrue(ListingValidator.isPublishable(listing()))
        XCTAssertTrue(ListingValidator.validate(listing()).isEmpty)
    }

    func testBundleIDValidation() {
        for invalid in ["focus", "com..focus", "-com.example", "com.example-", "com.ex ample"] {
            let issues = ListingValidator.validate(listing(id: invalid))
            XCTAssertTrue(
                issues.contains { $0.code == "bundleID.invalid" },
                "\(invalid) should be rejected"
            )
        }
        XCTAssertTrue(ListingValidator.isPublishable(listing(id: "io.github.some-dev.app2")))
    }

    func testNameLimitEnforced() {
        let long = LocalizedMetadata(locale: "en-US", name: String(repeating: "a", count: 31))
        let issues = ListingValidator.validate(listing(metadata: [long]))
        XCTAssertTrue(issues.contains { $0.code == "name.tooLong" && $0.severity == .error })
    }

    func testKeywordBudgetIsUTF8BytesNotCharacters() {
        // 60 Arabic characters ≈ 120 UTF-8 bytes: over the 100-byte budget
        // even though it is "only" 60 characters.
        let arabic = LocalizedMetadata(
            locale: "ar-EG", name: "مؤقت",
            keywords: String(repeating: "تركيز", count: 12)
        )
        let issues = ListingValidator.validate(
            listing(metadata: [arabic], primaryLocale: "ar-EG")
        )
        XCTAssertTrue(issues.contains { $0.code == "keywords.tooLong" })
    }

    func testRedundantKeywordIsWarningNotError() {
        let slice = LocalizedMetadata(
            locale: "en-US", name: "Focus Timer", keywords: "focus,study"
        )
        let issues = ListingValidator.validate(listing(metadata: [slice]))
        XCTAssertTrue(issues.contains { $0.code == "keywords.redundant" && $0.severity == .warning })
        XCTAssertTrue(ListingValidator.isPublishable(listing(metadata: [slice])))
    }

    func testAllIssuesReportedAtOnce() {
        let broken = listing(
            id: "not-a-bundle-id",
            metadata: [LocalizedMetadata(locale: "fr-FR", name: "")],
            primaryLocale: "en-US",
            price: .paid(amountMinorUnits: 0, currencyCode: "usd")
        )
        let codes = Set(ListingValidator.validate(broken).map(\.code))
        XCTAssertTrue(codes.isSuperset(of: [
            "bundleID.invalid", "name.empty", "metadata.primaryMissing",
            "price.nonPositive", "price.currency",
        ]))
    }

    func testDuplicateLocaleRejected() {
        let slices = [
            LocalizedMetadata(locale: "en-US", name: "Focus"),
            LocalizedMetadata(locale: "en_US", name: "Focus Again"),
        ]
        let issues = ListingValidator.validate(listing(metadata: slices))
        XCTAssertTrue(issues.contains { $0.code == "metadata.duplicateLocale" })
    }

    func testLocalizationFallbackChain() {
        let slices = [
            LocalizedMetadata(locale: "en-US", name: "Focus"),
            LocalizedMetadata(locale: "ar-SA", name: "تركيز"),
            LocalizedMetadata(locale: "de-DE", name: "Fokus"),
        ]
        let app = listing(metadata: slices)
        // Exact
        XCTAssertEqual(
            MetadataResolver.resolve(for: app, requestedLocale: "de-DE")?.name, "Fokus")
        // Same language, different region
        XCTAssertEqual(
            MetadataResolver.resolve(for: app, requestedLocale: "ar-EG")?.name, "تركيز")
        // Unknown language → primary locale
        XCTAssertEqual(
            MetadataResolver.resolve(for: app, requestedLocale: "ja-JP")?.name, "Focus")
        // Case/underscore-insensitive exact match
        XCTAssertEqual(
            MetadataResolver.resolve(for: app, requestedLocale: "EN_us")?.name, "Focus")
    }

    func testVersionParsingAndOrdering() {
        XCTAssertEqual(AppVersion(parsing: "1"), AppVersion(major: 1, minor: 0, patch: 0))
        XCTAssertEqual(AppVersion(parsing: "2.10.3"), AppVersion(major: 2, minor: 10, patch: 3))
        XCTAssertNil(AppVersion(parsing: "1.0-beta"))
        XCTAssertNil(AppVersion(parsing: "1..2"))
        XCTAssertNil(AppVersion(parsing: ""))
        XCTAssertTrue(AppVersion(major: 1, minor: 10, patch: 0)
            > AppVersion(major: 1, minor: 9, patch: 9))
    }

    func testTerritoryAvailability() {
        var app = listing()
        XCTAssertTrue(app.isAvailable(inTerritory: "EG"))  // empty = everywhere
        app.availableTerritories = ["EG", "SA"]
        XCTAssertTrue(app.isAvailable(inTerritory: "eg"))
        XCTAssertFalse(app.isAvailable(inTerritory: "US"))
    }
}

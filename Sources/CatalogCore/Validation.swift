import Foundation

/// A single problem found in a submitted listing.
///
/// Validation collects *all* issues instead of throwing on the first one:
/// a developer fixing a submission should get the complete list in one
/// round trip, the way real storefront review tooling behaves.
public struct ValidationIssue: Sendable, Equatable, CustomStringConvertible {
    public enum Severity: Sendable, Equatable {
        /// Blocks publication.
        case error
        /// Publishable, but almost certainly not what the developer meant.
        case warning
    }

    public var severity: Severity
    /// Stable machine-readable code, e.g. "name.tooLong". Safe to localize against.
    public var code: String
    /// Field path, e.g. "metadata[ar-EG].keywords".
    public var field: String
    public var message: String

    public init(severity: Severity, code: String, field: String, message: String) {
        self.severity = severity
        self.code = code
        self.field = field
        self.message = message
    }

    public var description: String {
        "[\(severity == .error ? "error" : "warning")] \(field): \(message) (\(code))"
    }
}

/// Storefront metadata limits, named so policy changes are one-line diffs
/// with an obvious blast radius.
public enum MetadataLimits {
    public static let name = 30
    public static let subtitle = 30
    public static let promotionalText = 170
    public static let description = 4_000
    /// Keywords are budgeted in *bytes* of UTF-8, not characters — a detail
    /// that bites non-Latin localizations first, so it is enforced as bytes.
    public static let keywordsUTF8Bytes = 100
}

public enum ListingValidator {
    public static func validate(_ listing: AppListing) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        validateIdentity(listing, into: &issues)
        validateClassification(listing, into: &issues)
        validateMetadata(listing, into: &issues)
        validateDates(listing, into: &issues)
        return issues
    }

    public static func isPublishable(_ listing: AppListing) -> Bool {
        !validate(listing).contains { $0.severity == .error }
    }

    // MARK: - Identity

    private static func validateIdentity(_ listing: AppListing, into issues: inout [ValidationIssue]) {
        if !isValidBundleID(listing.id.rawValue) {
            issues.append(.init(
                severity: .error, code: "bundleID.invalid", field: "id",
                message: "'\(listing.id.rawValue)' is not a valid reverse-DNS bundle identifier"
            ))
        }
        if listing.developerName.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(.init(
                severity: .error, code: "developerName.empty", field: "developerName",
                message: "Developer name must not be empty"
            ))
        }
    }

    /// Reverse-DNS: at least two dot-separated labels of letters, digits,
    /// and hyphens; labels must not start or end with a hyphen.
    static func isValidBundleID(_ value: String) -> Bool {
        let labels = value.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        for label in labels {
            guard !label.isEmpty, label.count <= 63,
                  !label.hasPrefix("-"), !label.hasSuffix("-"),
                  label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" })
            else { return false }
        }
        return true
    }

    // MARK: - Classification

    private static func validateClassification(_ listing: AppListing, into issues: inout [ValidationIssue]) {
        if let secondary = listing.secondaryCategory, secondary == listing.category {
            issues.append(.init(
                severity: .warning, code: "category.duplicate", field: "secondaryCategory",
                message: "Secondary category duplicates the primary category"
            ))
        }
        if case .paid(let amount, let currency) = listing.price {
            if amount <= 0 {
                issues.append(.init(
                    severity: .error, code: "price.nonPositive", field: "price",
                    message: "Paid apps must have a positive price; use .free for free apps"
                ))
            }
            if currency.count != 3 || !currency.allSatisfy({ $0.isLetter && $0.isUppercase }) {
                issues.append(.init(
                    severity: .error, code: "price.currency", field: "price",
                    message: "'\(currency)' is not an ISO 4217 currency code"
                ))
            }
        }
        for territory in listing.availableTerritories.sorted() {
            if territory.count != 2 || !territory.allSatisfy({ $0.isLetter && $0.isUppercase }) {
                issues.append(.init(
                    severity: .error, code: "territory.invalid", field: "availableTerritories",
                    message: "'\(territory)' is not an ISO 3166-1 alpha-2 territory code"
                ))
            }
        }
    }

    // MARK: - Metadata

    private static func validateMetadata(_ listing: AppListing, into issues: inout [ValidationIssue]) {
        if listing.metadata.isEmpty {
            issues.append(.init(
                severity: .error, code: "metadata.missing", field: "metadata",
                message: "At least one localized metadata slice is required"
            ))
            return
        }

        var seenLocales: Set<String> = []
        for slice in listing.metadata {
            let prefix = "metadata[\(slice.locale)]"
            let normalized = MetadataResolver.normalize(slice.locale)
            if !seenLocales.insert(normalized).inserted {
                issues.append(.init(
                    severity: .error, code: "metadata.duplicateLocale", field: prefix,
                    message: "Duplicate metadata for locale '\(slice.locale)'"
                ))
            }
            checkLength(slice.name, limit: MetadataLimits.name, field: "\(prefix).name",
                        code: "name", required: true, into: &issues)
            checkLength(slice.subtitle, limit: MetadataLimits.subtitle, field: "\(prefix).subtitle",
                        code: "subtitle", required: false, into: &issues)
            checkLength(slice.promotionalText, limit: MetadataLimits.promotionalText,
                        field: "\(prefix).promotionalText", code: "promotionalText",
                        required: false, into: &issues)
            checkLength(slice.description, limit: MetadataLimits.description,
                        field: "\(prefix).description", code: "description",
                        required: false, into: &issues)

            let keywordBytes = slice.keywords.utf8.count
            if keywordBytes > MetadataLimits.keywordsUTF8Bytes {
                issues.append(.init(
                    severity: .error, code: "keywords.tooLong", field: "\(prefix).keywords",
                    message: "Keywords use \(keywordBytes) UTF-8 bytes; limit is \(MetadataLimits.keywordsUTF8Bytes)"
                ))
            }
            // Keywords already present in the name/subtitle waste budget:
            // the index covers those fields anyway.
            let indexedText = (slice.name + " " + slice.subtitle).lowercased()
            for keyword in slice.keywordList where indexedText.contains(keyword) {
                issues.append(.init(
                    severity: .warning, code: "keywords.redundant", field: "\(prefix).keywords",
                    message: "Keyword '\(keyword)' already appears in the name or subtitle"
                ))
            }
        }

        if !listing.metadata.contains(where: {
            MetadataResolver.normalize($0.locale) == MetadataResolver.normalize(listing.primaryLocale)
        }) {
            issues.append(.init(
                severity: .error, code: "metadata.primaryMissing", field: "primaryLocale",
                message: "No metadata slice matches primary locale '\(listing.primaryLocale)'"
            ))
        }
    }

    private static func checkLength(
        _ value: String, limit: Int, field: String, code: String,
        required: Bool, into issues: inout [ValidationIssue]
    ) {
        if required && value.trimmingCharacters(in: .whitespaces).isEmpty {
            issues.append(.init(
                severity: .error, code: "\(code).empty", field: field,
                message: "Field must not be empty"
            ))
        }
        if value.count > limit {
            issues.append(.init(
                severity: .error, code: "\(code).tooLong", field: field,
                message: "\(value.count) characters; limit is \(limit)"
            ))
        }
    }

    // MARK: - Dates

    private static func validateDates(_ listing: AppListing, into issues: inout [ValidationIssue]) {
        if listing.lastUpdatedAt < listing.firstReleasedAt {
            issues.append(.init(
                severity: .error, code: "dates.inverted", field: "lastUpdatedAt",
                message: "Last update predates first release"
            ))
        }
    }
}

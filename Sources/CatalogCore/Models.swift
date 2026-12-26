import Foundation

/// Stable identity of an app in the catalog.
///
/// The raw value is the bundle identifier. It is validated at ingestion time
/// (see `ListingValidator`) rather than in this initializer, so that invalid
/// submissions can be represented, inspected, and reported back to the
/// developer with every problem listed at once instead of failing fast.
public struct AppID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public var description: String { rawValue }

    // Single-value coding: "com.example.app", not {"rawValue": "..."}.
    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct DeveloperID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let rawValue: String
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public var description: String { rawValue }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Primary storefront category. Raw values are stable wire identifiers;
/// display names are a localization concern and deliberately live elsewhere.
public enum Category: String, Sendable, Codable, CaseIterable {
    case business, developerTools, education, entertainment, finance
    case games, graphicsDesign, healthFitness, lifestyle, music
    case news, photoVideo, productivity, reference, shopping
    case socialNetworking, sports, travel, utilities, weather
}

/// Content age rating, ordered so `Comparable` expresses "at least as mature".
public enum AgeRating: Int, Sendable, Codable, CaseIterable, Comparable {
    case fourPlus = 4
    case ninePlus = 9
    case twelvePlus = 12
    case seventeenPlus = 17

    public static func < (lhs: AgeRating, rhs: AgeRating) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum PriceTier: Sendable, Codable, Equatable {
    case free
    case paid(amountMinorUnits: Int, currencyCode: String)

    public var isFree: Bool {
        if case .free = self { return true }
        return false
    }

    // Explicit wire format — {"type":"free"} /
    // {"type":"paid","amountMinorUnits":499,"currencyCode":"USD"} —
    // instead of Swift's synthesized enum encoding, which is neither
    // stable across refactors nor readable in a submission payload.
    private enum CodingKeys: String, CodingKey {
        case type, amountMinorUnits, currencyCode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .type) {
        case "free":
            self = .free
        case "paid":
            self = .paid(
                amountMinorUnits: try container.decode(Int.self, forKey: .amountMinorUnits),
                currencyCode: try container.decode(String.self, forKey: .currencyCode)
            )
        case let other:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: container,
                debugDescription: "Unknown price type '\(other)'"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .free:
            try container.encode("free", forKey: .type)
        case .paid(let amount, let currency):
            try container.encode("paid", forKey: .type)
            try container.encode(amount, forKey: .amountMinorUnits)
            try container.encode(currency, forKey: .currencyCode)
        }
    }
}

/// One localized slice of storefront metadata.
///
/// Character limits mirror real storefront constraints and are enforced by
/// `ListingValidator`, not here, for the same report-everything reason as
/// `AppID`.
public struct LocalizedMetadata: Sendable, Codable, Equatable {
    /// BCP-47 tag, e.g. "en-US", "ar-EG", "de-DE".
    public var locale: String
    public var name: String
    public var subtitle: String
    public var promotionalText: String
    public var description: String
    /// Comma-separated search keywords as submitted by the developer.
    public var keywords: String

    public init(
        locale: String,
        name: String,
        subtitle: String = "",
        promotionalText: String = "",
        description: String = "",
        keywords: String = ""
    ) {
        self.locale = locale
        self.name = name
        self.subtitle = subtitle
        self.promotionalText = promotionalText
        self.description = description
        self.keywords = keywords
    }

    public var keywordList: [String] {
        keywords.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
    }
}

/// A semantic version as shipped to the storefront.
public struct AppVersion: Sendable, Codable, Equatable, Comparable, CustomStringConvertible {
    public var major: Int
    public var minor: Int
    public var patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// Parses "1", "1.2", or "1.2.3". Returns nil for anything else,
    /// including pre-release suffixes, which storefront builds must not carry.
    public init?(parsing string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty,
                  part.allSatisfy({ $0.isNumber }),
                  let value = Int(part) else { return nil }
            numbers.append(value)
        }
        while numbers.count < 3 { numbers.append(0) }
        self.init(major: numbers[0], minor: numbers[1], patch: numbers[2])
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }

    public var description: String { "\(major).\(minor).\(patch)" }
}

/// The catalog record for one app: identity, classification, and every
/// localized metadata slice the developer submitted.
public struct AppListing: Sendable, Codable, Equatable, Identifiable {
    public var id: AppID
    public var developerID: DeveloperID
    public var developerName: String
    public var category: Category
    public var secondaryCategory: Category?
    public var ageRating: AgeRating
    public var price: PriceTier
    public var version: AppVersion
    /// Locale used when no better match exists for a storefront.
    public var primaryLocale: String
    public var metadata: [LocalizedMetadata]
    /// ISO 3166-1 alpha-2 storefronts where the app may be distributed.
    /// Empty means "all storefronts".
    public var availableTerritories: Set<String>
    public var firstReleasedAt: Date
    public var lastUpdatedAt: Date

    public init(
        id: AppID,
        developerID: DeveloperID,
        developerName: String,
        category: Category,
        secondaryCategory: Category? = nil,
        ageRating: AgeRating,
        price: PriceTier,
        version: AppVersion,
        primaryLocale: String,
        metadata: [LocalizedMetadata],
        availableTerritories: Set<String> = [],
        firstReleasedAt: Date,
        lastUpdatedAt: Date
    ) {
        self.id = id
        self.developerID = developerID
        self.developerName = developerName
        self.category = category
        self.secondaryCategory = secondaryCategory
        self.ageRating = ageRating
        self.price = price
        self.version = version
        self.primaryLocale = primaryLocale
        self.metadata = metadata
        self.availableTerritories = availableTerritories
        self.firstReleasedAt = firstReleasedAt
        self.lastUpdatedAt = lastUpdatedAt
    }

    public func isAvailable(inTerritory territory: String) -> Bool {
        availableTerritories.isEmpty || availableTerritories.contains(territory.uppercased())
    }
}

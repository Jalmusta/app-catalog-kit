import CatalogCore
import Foundation

/// Data categories a developer can declare collecting, modelled on the
/// storefront "nutrition label" taxonomy. Raw values are stable wire ids.
public enum DataCategory: String, Sendable, Codable, CaseIterable {
    case contactInfo
    case healthAndFitness
    case financialInfo
    case location
    case sensitiveInfo
    case contacts
    case userContent
    case browsingHistory
    case searchHistory
    case identifiers
    case purchases
    case usageData
    case diagnostics
    case otherData

    /// Categories where collection is sensitive enough that declaring them
    /// without a purpose is always a submission error, never a warning.
    public var isSensitive: Bool {
        switch self {
        case .healthAndFitness, .financialInfo, .location, .sensitiveInfo:
            return true
        default:
            return false
        }
    }
}

public enum DataPurpose: String, Sendable, Codable, CaseIterable {
    case thirdPartyAdvertising
    case developersAdvertising
    case analytics
    case productPersonalization
    case appFunctionality
    case other
}

/// One declared data practice: what is collected, why, and how it is tied
/// to the user. `usedForTracking` is the load-bearing flag — it drives the
/// tracking-consent prompt requirement and the label's top section.
public struct DataPractice: Sendable, Codable, Equatable, Hashable {
    public var category: DataCategory
    public var purposes: Set<DataPurpose>
    /// Linked to the user's identity (account, device id, etc.).
    public var linkedToIdentity: Bool
    /// Used to track the user across other companies' apps/sites.
    public var usedForTracking: Bool

    public init(
        category: DataCategory,
        purposes: Set<DataPurpose>,
        linkedToIdentity: Bool,
        usedForTracking: Bool
    ) {
        self.category = category
        self.purposes = purposes
        self.linkedToIdentity = linkedToIdentity
        self.usedForTracking = usedForTracking
    }
}

/// A developer's full privacy declaration for one app version.
public struct PrivacyDeclaration: Sendable, Codable, Equatable {
    public var appID: AppID
    public var version: AppVersion
    /// Explicit "we collect nothing" claim. Kept separate from an empty
    /// practices list so "not yet filled in" and "collects nothing" —
    /// which look identical as data — stay distinguishable.
    public var declaresNoDataCollected: Bool
    public var practices: [DataPractice]
    /// Whether the app presents a tracking-consent prompt before tracking.
    public var presentsTrackingConsentPrompt: Bool
    public var privacyPolicyURL: String?

    public init(
        appID: AppID,
        version: AppVersion,
        declaresNoDataCollected: Bool,
        practices: [DataPractice],
        presentsTrackingConsentPrompt: Bool,
        privacyPolicyURL: String? = nil
    ) {
        self.appID = appID
        self.version = version
        self.declaresNoDataCollected = declaresNoDataCollected
        self.practices = practices
        self.presentsTrackingConsentPrompt = presentsTrackingConsentPrompt
        self.privacyPolicyURL = privacyPolicyURL
    }

    public var tracksUser: Bool {
        practices.contains { $0.usedForTracking }
    }
}

/// The three label sections a user sees, derived from a declaration.
/// Derivation is pure and total: the label can never disagree with the
/// declaration it was derived from.
public struct PrivacyLabel: Sendable, Equatable {
    public var usedToTrackYou: [DataCategory]
    public var linkedToYou: [DataCategory]
    public var notLinkedToYou: [DataCategory]
    public var dataNotCollected: Bool

    public static func derive(from declaration: PrivacyDeclaration) -> PrivacyLabel {
        if declaration.declaresNoDataCollected && declaration.practices.isEmpty {
            return PrivacyLabel(
                usedToTrackYou: [], linkedToYou: [],
                notLinkedToYou: [], dataNotCollected: true
            )
        }
        // A category appears in exactly one section: the most severe one
        // that applies. Tracking outranks linked, linked outranks not-linked.
        var tracking: Set<DataCategory> = []
        var linked: Set<DataCategory> = []
        var notLinked: Set<DataCategory> = []
        for practice in declaration.practices {
            if practice.usedForTracking {
                tracking.insert(practice.category)
            } else if practice.linkedToIdentity {
                linked.insert(practice.category)
            } else {
                notLinked.insert(practice.category)
            }
        }
        linked.subtract(tracking)
        notLinked.subtract(tracking)
        notLinked.subtract(linked)
        let byRawValue: (DataCategory, DataCategory) -> Bool = { $0.rawValue < $1.rawValue }
        return PrivacyLabel(
            usedToTrackYou: tracking.sorted(by: byRawValue),
            linkedToYou: linked.sorted(by: byRawValue),
            notLinkedToYou: notLinked.sorted(by: byRawValue),
            dataNotCollected: false
        )
    }
}

public enum PrivacyValidator {
    public static func validate(_ declaration: PrivacyDeclaration) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []

        if declaration.declaresNoDataCollected && !declaration.practices.isEmpty {
            issues.append(.init(
                severity: .error, code: "privacy.contradiction", field: "declaresNoDataCollected",
                message: "Declares no data collected but lists \(declaration.practices.count) data practice(s)"
            ))
        }
        if !declaration.declaresNoDataCollected && declaration.practices.isEmpty {
            issues.append(.init(
                severity: .error, code: "privacy.incomplete", field: "practices",
                message: "Declaration is neither 'no data collected' nor a list of practices"
            ))
        }

        var seenCategories: Set<DataCategory> = []
        for practice in declaration.practices {
            let field = "practices[\(practice.category.rawValue)]"
            if !seenCategories.insert(practice.category).inserted {
                issues.append(.init(
                    severity: .error, code: "privacy.duplicateCategory", field: field,
                    message: "Category declared more than once; merge purposes into one entry"
                ))
            }
            if practice.purposes.isEmpty {
                issues.append(.init(
                    severity: .error, code: "privacy.purposeMissing", field: field,
                    message: "Collected data must declare at least one purpose"
                ))
            }
            if practice.usedForTracking {
                if !practice.linkedToIdentity {
                    // Tracking is definitionally about linking data to a user
                    // across contexts; "tracking but not linked" is incoherent.
                    issues.append(.init(
                        severity: .error, code: "privacy.trackingUnlinked", field: field,
                        message: "Data used for tracking must be declared as linked to identity"
                    ))
                }
                let advertisingPurposes: Set<DataPurpose> = [.thirdPartyAdvertising, .developersAdvertising]
                if practice.purposes.isDisjoint(with: advertisingPurposes) {
                    issues.append(.init(
                        severity: .warning, code: "privacy.trackingPurpose", field: field,
                        message: "Tracking usually serves advertising; verify the declared purposes"
                    ))
                }
            }
            if practice.category.isSensitive && practice.purposes == [.thirdPartyAdvertising] {
                issues.append(.init(
                    severity: .warning, code: "privacy.sensitiveForAds", field: field,
                    message: "Sensitive data collected solely for third-party advertising will draw review scrutiny"
                ))
            }
        }

        if declaration.tracksUser && !declaration.presentsTrackingConsentPrompt {
            issues.append(.init(
                severity: .error, code: "privacy.consentPromptMissing",
                field: "presentsTrackingConsentPrompt",
                message: "Apps that track must present a tracking-consent prompt before tracking"
            ))
        }
        if !declaration.practices.isEmpty {
            if let url = declaration.privacyPolicyURL {
                if !url.hasPrefix("https://") {
                    issues.append(.init(
                        severity: .error, code: "privacy.policyURL", field: "privacyPolicyURL",
                        message: "Privacy policy URL must be https"
                    ))
                }
            } else {
                issues.append(.init(
                    severity: .error, code: "privacy.policyMissing", field: "privacyPolicyURL",
                    message: "Apps that collect data must link a privacy policy"
                ))
            }
        }
        return issues
    }
}

/// What changed between two declarations — the review-relevant question
/// when a new version ships. Expansions (new categories, new tracking)
/// are what reviewers and users care about; contractions are good news
/// and reported separately so they cannot mask an expansion.
public struct PrivacyDiff: Sendable, Equatable {
    public var addedCategories: [DataCategory]
    public var removedCategories: [DataCategory]
    public var newlyTracking: [DataCategory]
    public var stoppedTracking: [DataCategory]
    public var newlyLinked: [DataCategory]

    public var isExpansion: Bool {
        !addedCategories.isEmpty || !newlyTracking.isEmpty || !newlyLinked.isEmpty
    }

    public static func between(
        _ old: PrivacyDeclaration,
        _ new: PrivacyDeclaration
    ) -> PrivacyDiff {
        let oldByCategory = Dictionary(
            old.practices.map { ($0.category, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let newByCategory = Dictionary(
            new.practices.map { ($0.category, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let oldCategories = Set(oldByCategory.keys)
        let newCategories = Set(newByCategory.keys)

        var newlyTracking: [DataCategory] = []
        var stoppedTracking: [DataCategory] = []
        var newlyLinked: [DataCategory] = []
        for category in oldCategories.intersection(newCategories) {
            let before = oldByCategory[category]!
            let after = newByCategory[category]!
            if !before.usedForTracking && after.usedForTracking {
                newlyTracking.append(category)
            }
            if before.usedForTracking && !after.usedForTracking {
                stoppedTracking.append(category)
            }
            if !before.linkedToIdentity && after.linkedToIdentity {
                newlyLinked.append(category)
            }
        }
        let byRawValue: (DataCategory, DataCategory) -> Bool = { $0.rawValue < $1.rawValue }
        return PrivacyDiff(
            addedCategories: newCategories.subtracting(oldCategories).sorted(by: byRawValue),
            removedCategories: oldCategories.subtracting(newCategories).sorted(by: byRawValue),
            newlyTracking: newlyTracking.sorted(by: byRawValue),
            stoppedTracking: stoppedTracking.sorted(by: byRawValue),
            newlyLinked: newlyLinked.sorted(by: byRawValue)
        )
    }
}

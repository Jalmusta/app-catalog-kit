import Foundation

/// The difference between two catalog snapshots, keyed by `AppID`.
///
/// Storefront sync and review queues both ask the same question —
/// "what changed since the last snapshot?" — and both need the answer
/// to be deterministic and field-level: a version bump is routine, a
/// price or age-rating change may need human review, and a territory
/// removal is a distribution decision. Collapsing all of that into
/// "changed" would force every consumer to re-diff by hand.
///
/// Output is sorted by bundle identifier so diffs are stable across
/// runs and can be snapshot-tested or committed as review artifacts.
public struct CatalogDiff: Sendable, Equatable {
    /// One field of a listing that differs between snapshots.
    public enum Field: String, Sendable, CaseIterable {
        case version
        case price
        case ageRating
        case category
        case developerName
        case territories
        case locales
        case metadata
    }

    public struct ListingChange: Sendable, Equatable {
        public var id: AppID
        public var fields: Set<Field>

        public init(id: AppID, fields: Set<Field>) {
            self.id = id
            self.fields = fields
        }
    }

    /// Listings present in the new snapshot only, sorted by ID.
    public var added: [AppID]
    /// Listings present in the old snapshot only, sorted by ID.
    public var removed: [AppID]
    /// Listings present in both whose tracked fields differ, sorted by ID.
    public var changed: [ListingChange]

    public var isEmpty: Bool { added.isEmpty && removed.isEmpty && changed.isEmpty }

    public init(added: [AppID], removed: [AppID], changed: [ListingChange]) {
        self.added = added
        self.removed = removed
        self.changed = changed
    }

    /// Diffs `old` against `new`.
    ///
    /// If a snapshot contains the same `AppID` twice, the last
    /// occurrence wins — the same rule a keyed store applying the
    /// snapshot in order would produce, so the diff describes what
    /// applying `new` over `old` would actually change.
    ///
    /// `lastUpdatedAt` alone does not count as a change: it moves on
    /// every resubmission, including no-op ones, and would drown the
    /// fields reviewers care about.
    public static func between(old: [AppListing], new: [AppListing]) -> CatalogDiff {
        let oldByID = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let newByID = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })

        let added = newByID.keys.filter { oldByID[$0] == nil }.sorted { $0.rawValue < $1.rawValue }
        let removed = oldByID.keys.filter { newByID[$0] == nil }.sorted { $0.rawValue < $1.rawValue }

        var changed: [ListingChange] = []
        for id in oldByID.keys where newByID[id] != nil {
            let before = oldByID[id]!
            let after = newByID[id]!
            var fields: Set<Field> = []
            if before.version != after.version { fields.insert(.version) }
            if before.price != after.price { fields.insert(.price) }
            if before.ageRating != after.ageRating { fields.insert(.ageRating) }
            if before.category != after.category
                || before.secondaryCategory != after.secondaryCategory {
                fields.insert(.category)
            }
            if before.developerName != after.developerName { fields.insert(.developerName) }
            if before.availableTerritories != after.availableTerritories {
                fields.insert(.territories)
            }
            if Set(before.metadata.map(\.locale)) != Set(after.metadata.map(\.locale)) {
                fields.insert(.locales)
            } else if before.metadata != after.metadata {
                // Same locale set, different content. Reported as
                // metadata only, so "added a language" and "edited
                // the description" stay distinguishable.
                fields.insert(.metadata)
            }
            if !fields.isEmpty {
                changed.append(ListingChange(id: id, fields: fields))
            }
        }
        changed.sort { $0.id.rawValue < $1.id.rawValue }

        return CatalogDiff(added: added, removed: removed, changed: changed)
    }
}

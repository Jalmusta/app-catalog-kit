import CatalogCore
import Foundation

public struct Review: Sendable, Codable, Equatable, Identifiable {
    public var id: String
    public var appID: AppID
    public var authorID: String
    /// 1...5
    public var rating: Int
    public var title: String
    public var body: String
    public var createdAt: Date
    /// The author actually installed/purchased the app. Unverified reviews
    /// are displayed but weighted less in aggregates.
    public var isVerifiedInstall: Bool
    public var helpfulVotes: Int
    public var totalVotes: Int
    /// Version the review was written against, when known. Reviews for a
    /// version three majors ago should not silently define today's rating.
    public var appVersion: AppVersion?

    public init(
        id: String,
        appID: AppID,
        authorID: String,
        rating: Int,
        title: String = "",
        body: String = "",
        createdAt: Date,
        isVerifiedInstall: Bool,
        helpfulVotes: Int = 0,
        totalVotes: Int = 0,
        appVersion: AppVersion? = nil
    ) {
        self.id = id
        self.appID = appID
        self.authorID = authorID
        self.rating = rating
        self.title = title
        self.body = body
        self.createdAt = createdAt
        self.isVerifiedInstall = isVerifiedInstall
        self.helpfulVotes = helpfulVotes
        self.totalVotes = totalVotes
        self.appVersion = appVersion
    }
}

/// Aggregate rating with the two corrections storefronts actually need:
/// verified installs count more, and old reviews decay so a fixed bug
/// stops haunting an app forever.
public enum RatingAggregator {
    public struct Aggregate: Sendable, Equatable {
        public var weightedAverage: Double
        public var reviewCount: Int
        /// Histogram indexed by star rating 1...5.
        public var histogram: [Int: Int]
    }

    public static func aggregate(
        _ reviews: [Review],
        now: Date,
        halfLifeDays: Double = 365,
        unverifiedWeight: Double = 0.25
    ) -> Aggregate {
        var weightedSum = 0.0
        var totalWeight = 0.0
        var histogram: [Int: Int] = [:]
        for review in reviews where (1...5).contains(review.rating) {
            histogram[review.rating, default: 0] += 1
            let ageDays = max(now.timeIntervalSince(review.createdAt) / 86_400, 0)
            let recencyWeight = pow(0.5, ageDays / halfLifeDays)
            let trustWeight = review.isVerifiedInstall ? 1.0 : unverifiedWeight
            let weight = recencyWeight * trustWeight
            weightedSum += Double(review.rating) * weight
            totalWeight += weight
        }
        return Aggregate(
            weightedAverage: totalWeight > 0 ? weightedSum / totalWeight : 0,
            reviewCount: reviews.count,
            histogram: histogram
        )
    }

    /// Wilson score lower bound for "helpful" ordering.
    ///
    /// Sorting by raw helpful ratio puts 1/1 above 480/500. The Wilson
    /// lower bound is the standard fix: it prices in sample size.
    public static func helpfulnessScore(helpful: Int, total: Int, z: Double = 1.96) -> Double {
        guard total > 0, helpful >= 0, helpful <= total else { return 0 }
        let n = Double(total)
        let p = Double(helpful) / n
        let denominator = 1 + z * z / n
        let centre = p + z * z / (2 * n)
        let margin = z * ((p * (1 - p) + z * z / (4 * n)) / n).squareRoot()
        return (centre - margin) / denominator
    }

    /// Most-helpful first; ties break toward newer reviews, then id, so
    /// ordering is stable across pagination requests.
    public static func sortByHelpfulness(_ reviews: [Review]) -> [Review] {
        reviews.sorted {
            let lhs = helpfulnessScore(helpful: $0.helpfulVotes, total: $0.totalVotes)
            let rhs = helpfulnessScore(helpful: $1.helpfulVotes, total: $1.totalVotes)
            if lhs != rhs { return lhs > rhs }
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id < $1.id
        }
    }
}

/// Near-duplicate review detection via word shingles + Jaccard similarity.
///
/// Copy-pasted review farms reuse text with light edits; shingle overlap
/// catches that where exact-match hashing does not, and stays cheap enough
/// to run at ingestion time.
public enum DuplicateDetector {
    public static func shingles(of text: String, size: Int = 3) -> Set<String> {
        let words = text.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
        guard words.count >= size else {
            return words.isEmpty ? [] : [words.joined(separator: " ")]
        }
        var result: Set<String> = []
        for index in 0...(words.count - size) {
            result.insert(words[index..<(index + size)].joined(separator: " "))
        }
        return result
    }

    public static func similarity(_ a: String, _ b: String) -> Double {
        let shinglesA = shingles(of: a)
        let shinglesB = shingles(of: b)
        guard !shinglesA.isEmpty, !shinglesB.isEmpty else { return 0 }
        let intersection = shinglesA.intersection(shinglesB).count
        let union = shinglesA.union(shinglesB).count
        return Double(intersection) / Double(union)
    }

    /// Pairs (by review id) whose bodies are suspiciously alike.
    /// Same-author pairs are excluded: an author repeating themselves is
    /// a different problem with a different remedy.
    public static func suspiciousPairs(
        in reviews: [Review],
        threshold: Double = 0.8
    ) -> [(first: String, second: String, similarity: Double)] {
        var pairs: [(String, String, Double)] = []
        for i in reviews.indices {
            for j in reviews.indices where j > i {
                let a = reviews[i]
                let b = reviews[j]
                guard a.authorID != b.authorID else { continue }
                let score = similarity(a.title + " " + a.body, b.title + " " + b.body)
                if score >= threshold {
                    pairs.append((a.id, b.id, score))
                }
            }
        }
        return pairs.sorted { $0.2 > $1.2 }
    }
}

/// Prioritizes the moderation queue so the worst content is reviewed first
/// when reviewer capacity is the bottleneck — which it always is.
public enum ModerationQueue {
    public struct ScoredReview: Sendable {
        public var review: Review
        public var priority: Double
        public var signals: [String]
    }

    public static func prioritize(
        _ reviews: [Review],
        duplicateReviewIDs: Set<String> = []
    ) -> [ScoredReview] {
        reviews.map { review in
            var priority = 0.0
            var signals: [String] = []
            if !review.isVerifiedInstall {
                priority += 1
                signals.append("unverified-install")
            }
            if duplicateReviewIDs.contains(review.id) {
                priority += 3
                signals.append("near-duplicate-text")
            }
            // Rating extremes with no body text are the classic shape of
            // incentivized/fake reviews; a written 1-star review is usually
            // a genuinely angry user and needs no moderation.
            let bodyLength = review.body.trimmingCharacters(in: .whitespaces).count
            if (review.rating == 1 || review.rating == 5), bodyLength < 10 {
                priority += 2
                signals.append("extreme-rating-no-text")
            }
            if review.body.contains("http://") || review.body.contains("https://") {
                priority += 2
                signals.append("contains-link")
            }
            return ScoredReview(review: review, priority: priority, signals: signals)
        }
        .sorted {
            if $0.priority != $1.priority { return $0.priority > $1.priority }
            return $0.review.id < $1.review.id
        }
    }
}

import CatalogCore
import Foundation

/// Signals for one app over a chart window. All counts are already
/// deduplicated upstream (one install per account/device); ranking math
/// cannot fix double-counted inputs, so that contract is explicit.
public struct AppSignals: Sendable, Equatable {
    public var appID: AppID
    /// Installs per day, oldest first, covering the chart window.
    public var dailyInstalls: [Int]
    public var ratingSum: Int
    public var ratingCount: Int
    /// Fraction of installers still active on day 7, in [0, 1].
    public var day7Retention: Double
    public var daysSinceRelease: Int
    public var daysSinceLastUpdate: Int

    public init(
        appID: AppID,
        dailyInstalls: [Int],
        ratingSum: Int,
        ratingCount: Int,
        day7Retention: Double,
        daysSinceRelease: Int,
        daysSinceLastUpdate: Int
    ) {
        self.appID = appID
        self.dailyInstalls = dailyInstalls
        self.ratingSum = ratingSum
        self.ratingCount = ratingCount
        self.day7Retention = day7Retention
        self.daysSinceRelease = daysSinceRelease
        self.daysSinceLastUpdate = daysSinceLastUpdate
    }

    public var averageRating: Double {
        ratingCount > 0 ? Double(ratingSum) / Double(ratingCount) : 0
    }
}

/// Bayesian average rating: shrinks small samples toward the catalog mean.
///
/// Without shrinkage, an app with two 5-star ratings outranks one with
/// 100k ratings averaging 4.8 — the single most common chart bug. The
/// prior weight is the number of "phantom" ratings at the catalog mean.
public enum BayesianRating {
    public static func score(
        ratingSum: Int,
        ratingCount: Int,
        catalogMean: Double,
        priorWeight: Double = 50
    ) -> Double {
        guard ratingCount > 0 else { return catalogMean }
        return (Double(ratingSum) + priorWeight * catalogMean)
            / (Double(ratingCount) + priorWeight)
    }
}

public struct RankedApp: Sendable, Equatable {
    public var appID: AppID
    public var rank: Int
    public var score: Double
    /// Per-component contributions, for chart debugging and developer
    /// transparency reports. Keys are stable component names.
    public var components: [String: Double]
}

/// Chart ranking as a weighted blend of normalized components.
///
/// Every component is normalized to [0, 1] across the candidate set before
/// weighting, so weights mean what they say regardless of raw magnitudes
/// (installs in millions vs. retention in fractions). Ties break on app id
/// so chart order is reproducible from the same inputs.
public struct ChartRanker: Sendable {
    public struct Weights: Sendable, Equatable {
        public var velocity: Double = 0.45
        public var rating: Double = 0.25
        public var retention: Double = 0.20
        public var freshness: Double = 0.10
        public init() {}
    }

    public var weights: Weights
    /// Half-life, in days, for install velocity decay.
    public var velocityHalfLifeDays: Double
    public var ratingPriorWeight: Double

    public init(
        weights: Weights = Weights(),
        velocityHalfLifeDays: Double = 3.0,
        ratingPriorWeight: Double = 50
    ) {
        self.weights = weights
        self.velocityHalfLifeDays = velocityHalfLifeDays
        self.ratingPriorWeight = ratingPriorWeight
    }

    /// Exponentially decayed install velocity: yesterday counts more than
    /// last week, which is what makes a chart feel alive without letting
    /// a single launch-day spike pin an app at #1 for a month.
    public func velocity(of signals: AppSignals) -> Double {
        let count = signals.dailyInstalls.count
        var total = 0.0
        for (index, installs) in signals.dailyInstalls.enumerated() {
            let ageInDays = Double(count - 1 - index)
            total += Double(installs) * pow(0.5, ageInDays / velocityHalfLifeDays)
        }
        return total
    }

    /// Freshness rewards recent updates, decaying over ~90 days. It is a
    /// tie-breaker-sized weight on purpose: "recently updated" must never
    /// outrank "people actually install and keep this".
    public func freshness(of signals: AppSignals) -> Double {
        exp(-Double(max(signals.daysSinceLastUpdate, 0)) / 90.0)
    }

    public func rank(_ candidates: [AppSignals], limit: Int = 100) -> [RankedApp] {
        guard !candidates.isEmpty, limit > 0 else { return [] }

        let totalRatings = candidates.reduce(0) { $0 + $1.ratingCount }
        let catalogMean = totalRatings > 0
            ? Double(candidates.reduce(0) { $0 + $1.ratingSum }) / Double(totalRatings)
            : 3.5

        let velocities = candidates.map { velocity(of: $0) }
        let logVelocities = velocities.map { log1p($0) }
        let ratings = candidates.map {
            BayesianRating.score(
                ratingSum: $0.ratingSum, ratingCount: $0.ratingCount,
                catalogMean: catalogMean, priorWeight: ratingPriorWeight
            ) / 5.0
        }
        let retentions = candidates.map { min(max($0.day7Retention, 0), 1) }
        let freshnesses = candidates.map { freshness(of: $0) }

        let normalizedVelocity = normalize(logVelocities)
        let normalizedRating = normalize(ratings)
        let normalizedRetention = normalize(retentions)
        let normalizedFreshness = normalize(freshnesses)

        var scored: [(appID: AppID, score: Double, components: [String: Double])] = []
        for index in candidates.indices {
            let components: [String: Double] = [
                "velocity": weights.velocity * normalizedVelocity[index],
                "rating": weights.rating * normalizedRating[index],
                "retention": weights.retention * normalizedRetention[index],
                "freshness": weights.freshness * normalizedFreshness[index],
            ]
            scored.append((
                candidates[index].appID,
                components.values.reduce(0, +),
                components
            ))
        }

        return scored
            .sorted {
                if $0.score != $1.score { return $0.score > $1.score }
                return $0.appID.rawValue < $1.appID.rawValue
            }
            .prefix(limit)
            .enumerated()
            .map { offset, entry in
                RankedApp(appID: entry.appID, rank: offset + 1,
                          score: entry.score, components: entry.components)
            }
    }

    /// Min-max normalization. A constant component maps to 0.5 for everyone
    /// (no signal, no penalty) instead of dividing by zero.
    private func normalize(_ values: [Double]) -> [Double] {
        guard let low = values.min(), let high = values.max() else { return values }
        guard high > low else { return values.map { _ in 0.5 } }
        return values.map { ($0 - low) / (high - low) }
    }
}

/// Detects install bursts that look manufactured rather than organic.
///
/// A z-score over the app's own history: a launch spike is normal for a
/// new app (short history, low mean), so the detector requires both a
/// minimum history and a minimum absolute volume before it will flag.
/// Flagging is a signal for human review, never an automatic demotion —
/// a featuring or a viral moment produces the same shape.
public enum BurstDetector {
    public struct Verdict: Sendable, Equatable {
        public var isSuspicious: Bool
        public var zScore: Double
        public var reason: String
    }

    public static func evaluate(
        dailyInstalls: [Int],
        minimumHistoryDays: Int = 14,
        minimumVolume: Int = 1_000,
        zThreshold: Double = 6.0
    ) -> Verdict {
        guard dailyInstalls.count > minimumHistoryDays else {
            return Verdict(isSuspicious: false, zScore: 0,
                           reason: "Insufficient history (\(dailyInstalls.count) days)")
        }
        let history = dailyInstalls.dropLast().map(Double.init)
        let today = Double(dailyInstalls.last ?? 0)
        guard today >= Double(minimumVolume) else {
            return Verdict(isSuspicious: false, zScore: 0,
                           reason: "Volume below review floor")
        }
        let mean = history.reduce(0, +) / Double(history.count)
        let variance = history.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
            / Double(history.count)
        let standardDeviation = variance.squareRoot()
        // A perfectly flat history makes any jump infinite-sigma; floor the
        // deviation at 5% of the mean so the score stays interpretable.
        let flooredDeviation = max(standardDeviation, mean * 0.05, 1)
        let z = (today - mean) / flooredDeviation
        return Verdict(
            isSuspicious: z > zThreshold,
            zScore: z,
            reason: z > zThreshold
                ? "Today is \(String(format: "%.1f", z))σ above the app's own baseline"
                : "Within normal variation for this app"
        )
    }
}

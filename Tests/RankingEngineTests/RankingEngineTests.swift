import CatalogCore
import RankingEngine
import XCTest

final class RankingEngineTests: XCTestCase {
    private func signals(
        _ id: String,
        installs: [Int],
        ratingSum: Int = 0,
        ratingCount: Int = 0,
        retention: Double = 0.3,
        updatedDaysAgo: Int = 30
    ) -> AppSignals {
        AppSignals(
            appID: AppID(id),
            dailyInstalls: installs,
            ratingSum: ratingSum,
            ratingCount: ratingCount,
            day7Retention: retention,
            daysSinceRelease: 365,
            daysSinceLastUpdate: updatedDaysAgo
        )
    }

    func testBayesianShrinkage() {
        // Two 5-star ratings must not beat 10k ratings averaging 4.8.
        let tiny = BayesianRating.score(ratingSum: 10, ratingCount: 2, catalogMean: 4.0)
        let proven = BayesianRating.score(ratingSum: 48_000, ratingCount: 10_000, catalogMean: 4.0)
        XCTAssertLessThan(tiny, proven)
        XCTAssertEqual(
            BayesianRating.score(ratingSum: 0, ratingCount: 0, catalogMean: 4.2), 4.2)
    }

    func testVelocityDecays() {
        let ranker = ChartRanker(velocityHalfLifeDays: 3)
        let recent = signals("com.example.a", installs: [0, 0, 0, 1000])
        let old = signals("com.example.b", installs: [1000, 0, 0, 0])
        XCTAssertGreaterThan(ranker.velocity(of: recent), ranker.velocity(of: old))
        // Three days old at a 3-day half-life is worth half.
        let threeDaysOld = signals("com.example.c", installs: [1000, 0, 0, 0])
        XCTAssertEqual(ranker.velocity(of: threeDaysOld), 500, accuracy: 1)
    }

    func testRankingOrdersAndExplains() {
        let strong = signals(
            "com.example.strong", installs: [5000, 6000, 7000],
            ratingSum: 48_000, ratingCount: 10_000, retention: 0.6, updatedDaysAgo: 2)
        let weak = signals(
            "com.example.weak", installs: [10, 12, 9],
            ratingSum: 30, ratingCount: 10, retention: 0.05, updatedDaysAgo: 300)
        let ranked = ChartRanker().rank([weak, strong])
        XCTAssertEqual(ranked.map(\.appID.rawValue),
                       ["com.example.strong", "com.example.weak"])
        XCTAssertEqual(ranked.map(\.rank), [1, 2])
        for entry in ranked {
            XCTAssertEqual(
                entry.components.values.reduce(0, +), entry.score, accuracy: 1e-9)
        }
    }

    func testRankingIsDeterministicUnderPermutation() {
        var apps: [AppSignals] = []
        for index in 0..<20 {
            let installs: [Int] = [100 * (index + 1), 120 * (index + 1)]
            apps.append(signals(
                "com.example.app\(index)",
                installs: installs,
                ratingSum: 400 + index, ratingCount: 100,
                retention: Double(index) / 40
            ))
        }
        let forward = ChartRanker().rank(apps).map(\.appID.rawValue)
        let reversed = ChartRanker().rank(Array(apps.reversed())).map(\.appID.rawValue)
        XCTAssertEqual(forward, reversed)
    }

    func testSingleCandidateAndEmpty() {
        XCTAssertTrue(ChartRanker().rank([]).isEmpty)
        let only = ChartRanker().rank([signals("com.example.only", installs: [5])])
        XCTAssertEqual(only.count, 1)
        XCTAssertEqual(only.first?.rank, 1)
    }

    func testBurstDetection() {
        // Flat baseline, then a 40x jump: flag for review.
        let burst = Array(repeating: 1000, count: 20) + [40_000]
        XCTAssertTrue(BurstDetector.evaluate(dailyInstalls: burst).isSuspicious)
        // Organic growth: no flag.
        let organic = (0..<21).map { 1000 + $0 * 150 }
        XCTAssertFalse(BurstDetector.evaluate(dailyInstalls: organic).isSuspicious)
        // Launch spike with short history: not enough evidence.
        XCTAssertFalse(BurstDetector.evaluate(dailyInstalls: [10, 50, 90_000]).isSuspicious)
        // Huge relative jump, trivial absolute volume: not worth review.
        let tiny = Array(repeating: 2, count: 20) + [500]
        XCTAssertFalse(BurstDetector.evaluate(dailyInstalls: tiny).isSuspicious)
    }
}

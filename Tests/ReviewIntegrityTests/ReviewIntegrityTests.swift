import CatalogCore
import ReviewIntegrity
import XCTest

final class ReviewIntegrityTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_760_000_000)

    private func review(
        _ id: String,
        author: String = "user-1",
        rating: Int = 5,
        body: String = "Works exactly as described, fast and reliable every day.",
        daysAgo: Double = 0,
        verified: Bool = true,
        helpful: Int = 0,
        total: Int = 0
    ) -> Review {
        Review(
            id: id,
            appID: AppID("com.example.focus"),
            authorID: author,
            rating: rating,
            body: body,
            createdAt: now.addingTimeInterval(-daysAgo * 86_400),
            isVerifiedInstall: verified,
            helpfulVotes: helpful,
            totalVotes: total
        )
    }

    func testVerifiedReviewsWeighMore() {
        let reviews = [
            review("a", rating: 5, verified: true),
            review("b", author: "user-2", rating: 1, verified: false),
        ]
        let aggregate = RatingAggregator.aggregate(reviews, now: now)
        // Unweighted mean would be 3.0; verified 5★ dominates.
        XCTAssertGreaterThan(aggregate.weightedAverage, 4.0)
        XCTAssertEqual(aggregate.histogram[5], 1)
        XCTAssertEqual(aggregate.histogram[1], 1)
    }

    func testOldReviewsDecay() {
        let reviews = [
            review("old", rating: 1, daysAgo: 730),
            review("new", author: "user-2", rating: 5, daysAgo: 0),
        ]
        let aggregate = RatingAggregator.aggregate(reviews, now: now, halfLifeDays: 365)
        XCTAssertGreaterThan(aggregate.weightedAverage, 4.0)
    }

    func testWilsonHelpfulness() {
        // 1/1 must not outrank 480/500.
        let thin = RatingAggregator.helpfulnessScore(helpful: 1, total: 1)
        let proven = RatingAggregator.helpfulnessScore(helpful: 480, total: 500)
        XCTAssertLessThan(thin, proven)
        XCTAssertEqual(RatingAggregator.helpfulnessScore(helpful: 0, total: 0), 0)

        let sorted = RatingAggregator.sortByHelpfulness([
            review("thin", helpful: 1, total: 1),
            review("proven", author: "user-2", helpful: 480, total: 500),
        ])
        XCTAssertEqual(sorted.first?.id, "proven")
    }

    func testNearDuplicateDetection() {
        let original = "This app changed my life completely, best purchase ever made"
        let lightlyEdited = "This app changed my life completely, best purchase ever"
        let different = "Crashes on launch since the last update, please fix it soon"
        XCTAssertGreaterThan(DuplicateDetector.similarity(original, lightlyEdited), 0.8)
        XCTAssertLessThan(DuplicateDetector.similarity(original, different), 0.3)

        let pairs = DuplicateDetector.suspiciousPairs(in: [
            review("r1", author: "farm-1", body: original),
            review("r2", author: "farm-2", body: lightlyEdited),
            review("r3", author: "real-user", body: different),
        ])
        XCTAssertEqual(pairs.count, 1)
        XCTAssertEqual(Set([pairs[0].first, pairs[0].second]), ["r1", "r2"])
    }

    func testSameAuthorDuplicatesExcluded() {
        let text = "Great app, use it every single day for my work"
        let pairs = DuplicateDetector.suspiciousPairs(in: [
            review("r1", author: "same", body: text),
            review("r2", author: "same", body: text),
        ])
        XCTAssertTrue(pairs.isEmpty)
    }

    func testModerationPrioritization() {
        let queue = ModerationQueue.prioritize(
            [
                review("genuine", rating: 1,
                       body: "Since the update the sync button does nothing at all."),
                review("fake", author: "user-2", rating: 5, body: "great",
                       verified: false),
                review("spam", author: "user-3", rating: 5,
                       body: "Earn money fast at https://example.invalid now"),
            ],
            duplicateReviewIDs: ["fake"]
        )
        XCTAssertEqual(queue.first?.review.id, "fake")
        XCTAssertEqual(queue.last?.review.id, "genuine")
        XCTAssertTrue(queue.first?.signals.contains("near-duplicate-text") ?? false)
    }
}

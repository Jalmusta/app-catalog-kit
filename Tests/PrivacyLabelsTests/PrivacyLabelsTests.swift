import CatalogCore
import PrivacyLabels
import XCTest

final class PrivacyLabelsTests: XCTestCase {
    private func declaration(
        noData: Bool = false,
        practices: [DataPractice] = [],
        prompt: Bool = false,
        policy: String? = "https://example.com/privacy"
    ) -> PrivacyDeclaration {
        PrivacyDeclaration(
            appID: AppID("com.example.focus"),
            version: AppVersion(major: 2, minor: 0, patch: 0),
            declaresNoDataCollected: noData,
            practices: practices,
            presentsTrackingConsentPrompt: prompt,
            privacyPolicyURL: policy
        )
    }

    func testDataNotCollectedLabel() {
        let label = PrivacyLabel.derive(from: declaration(noData: true, policy: nil))
        XCTAssertTrue(label.dataNotCollected)
        XCTAssertTrue(PrivacyValidator.validate(
            declaration(noData: true, policy: nil)).isEmpty)
    }

    func testContradictionRejected() {
        let practice = DataPractice(
            category: .identifiers, purposes: [.analytics],
            linkedToIdentity: true, usedForTracking: false)
        let issues = PrivacyValidator.validate(
            declaration(noData: true, practices: [practice]))
        XCTAssertTrue(issues.contains { $0.code == "privacy.contradiction" })
    }

    func testTrackingRequiresConsentPrompt() {
        let tracking = DataPractice(
            category: .identifiers, purposes: [.thirdPartyAdvertising],
            linkedToIdentity: true, usedForTracking: true)
        let withoutPrompt = PrivacyValidator.validate(
            declaration(practices: [tracking], prompt: false))
        XCTAssertTrue(withoutPrompt.contains { $0.code == "privacy.consentPromptMissing" })
        let withPrompt = PrivacyValidator.validate(
            declaration(practices: [tracking], prompt: true))
        XCTAssertFalse(withPrompt.contains { $0.severity == .error })
    }

    func testTrackingMustBeLinked() {
        let incoherent = DataPractice(
            category: .usageData, purposes: [.thirdPartyAdvertising],
            linkedToIdentity: false, usedForTracking: true)
        let issues = PrivacyValidator.validate(
            declaration(practices: [incoherent], prompt: true))
        XCTAssertTrue(issues.contains { $0.code == "privacy.trackingUnlinked" })
    }

    func testLabelSectionsAreExclusiveAndSevereFirst() {
        let practices = [
            DataPractice(category: .identifiers, purposes: [.thirdPartyAdvertising],
                         linkedToIdentity: true, usedForTracking: true),
            DataPractice(category: .contactInfo, purposes: [.appFunctionality],
                         linkedToIdentity: true, usedForTracking: false),
            DataPractice(category: .diagnostics, purposes: [.analytics],
                         linkedToIdentity: false, usedForTracking: false),
        ]
        let label = PrivacyLabel.derive(
            from: declaration(practices: practices, prompt: true))
        XCTAssertEqual(label.usedToTrackYou, [.identifiers])
        XCTAssertEqual(label.linkedToYou, [.contactInfo])
        XCTAssertEqual(label.notLinkedToYou, [.diagnostics])
        XCTAssertFalse(label.dataNotCollected)
    }

    func testPrivacyExpansionDiff() {
        let old = declaration(practices: [
            DataPractice(category: .diagnostics, purposes: [.analytics],
                         linkedToIdentity: false, usedForTracking: false),
        ])
        let new = declaration(practices: [
            DataPractice(category: .diagnostics, purposes: [.analytics],
                         linkedToIdentity: true, usedForTracking: false),
            DataPractice(category: .location, purposes: [.thirdPartyAdvertising],
                         linkedToIdentity: true, usedForTracking: true),
        ], prompt: true)
        let diff = PrivacyDiff.between(old, new)
        XCTAssertEqual(diff.addedCategories, [.location])
        XCTAssertEqual(diff.newlyLinked, [.diagnostics])
        XCTAssertTrue(diff.isExpansion)

        let contraction = PrivacyDiff.between(new, old)
        XCTAssertEqual(contraction.removedCategories, [.location])
        XCTAssertFalse(contraction.isExpansion)
    }

    func testMissingPolicyAndPurpose() {
        let practice = DataPractice(
            category: .location, purposes: [],
            linkedToIdentity: true, usedForTracking: false)
        let codes = Set(PrivacyValidator.validate(
            declaration(practices: [practice], policy: nil)).map(\.code))
        XCTAssertTrue(codes.contains("privacy.purposeMissing"))
        XCTAssertTrue(codes.contains("privacy.policyMissing"))
    }
}

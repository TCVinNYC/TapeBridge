import XCTest
@testable import TapeBridge
import TapeBridgeKit

final class UpdateCheckerTests: XCTestCase {
    private let store = "dev.tapebridge.tests.updates"
    private var preferences: Preferences { Preferences(environment: ["TAPEBRIDGE_PREFERENCES": store]) }
    override func setUp() { UserDefaults.standard.removePersistentDomain(forName: store) }
    override func tearDown() { setUp() }

    private func checker(offering version: String?, counting count: @escaping () -> Void = {}) -> UpdateChecker {
        UpdateChecker(repository: "a/b", current: "0.8.0", preferences: preferences) { _, answered in
            count()
            answered(version.map { Data(#"{"tag_name":"v\#($0)","html_url":"https://github.com/a/b/releases/tag/v\#($0)"}"#.utf8) })
        }
    }

    func testTellsOnceAboutANewVersion() {
        let updates = checker(offering: "0.9.0")
        updates.check()
        XCTAssertEqual(updates.announced?.version, AppVersion("0.9"))
        updates.dismiss()
        XCTAssertNil(updates.announced)
        updates.check()
        XCTAssertNil(updates.announced, "it was closed")
        guard case .available = updates.state else { return XCTFail("but someone who asks is told") }
        let next = checker(offering: "0.10.0")
        next.check()
        XCTAssertNotNil(next.announced)
        for version in ["0.8.0", "0.7.9"] {
            let same = checker(offering: version)
            same.check()
            XCTAssertEqual(same.state, .upToDate, version)
            XCTAssertNil(same.announced)
        }
        let silent = checker(offering: nil)
        silent.check()
        XCTAssertEqual(silent.state, .failed)
    }

    func testAsksOnceADayAndOnlyIfAllowed() {
        var questions = 0
        let updates = checker(offering: "0.8.0") { questions += 1 }, start = Date()
        updates.checkIfDue(now: start)
        updates.checkIfDue(now: start + 3600)
        XCTAssertEqual(questions, 1)
        updates.checkIfDue(now: start + 25 * 3600)
        XCTAssertEqual(questions, 2)
        updates.isAutomatic = false
        updates.checkIfDue(now: start + 100 * 3600)
        XCTAssertEqual(questions, 2)
        XCTAssertFalse(UpdateChecker(repository: "", current: "0.8.0", preferences: preferences).isPossible)
    }

    func testAppearanceIsRemembered() {
        for choice in Appearance.allCases {
            AppearanceSetting(preferences: preferences).choice = choice
            XCTAssertEqual(AppearanceSetting(preferences: preferences).choice, choice)
        }
    }
}

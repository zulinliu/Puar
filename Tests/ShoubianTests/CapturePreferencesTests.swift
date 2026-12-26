import Foundation
import XCTest
@testable import Shoubian

final class CapturePreferencesTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "capture-preferences-tests-(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testDefaultBoxKey() {
        XCTAssertEqual(CapturePreferences.defaultBoxKey, "capture.defaultBox")
    }

    func testMissingAndBooleanValues() {
        XCTAssertTrue(CapturePreferences.defaultBox(in: defaults))

        defaults.set(false, forKey: CapturePreferences.defaultBoxKey)
        XCTAssertFalse(CapturePreferences.defaultBox(in: defaults))

        defaults.set(true, forKey: CapturePreferences.defaultBoxKey)
        XCTAssertTrue(CapturePreferences.defaultBox(in: defaults))
    }

    func testInvalidTypesFallBackToTrue() {
        let invalidValues: [Any] = [
            "false",
            [false],
            ["enabled": false],
            0,
            1,
            0.0,
            NSNumber(value: 1)
        ]

        for value in invalidValues {
            defaults.set(value, forKey: CapturePreferences.defaultBoxKey)
            XCTAssertTrue(CapturePreferences.defaultBox(in: defaults), "Unexpected value accepted: \(value)")
        }
    }

    func testRemovingValueRestoresTrue() {
        defaults.set(false, forKey: CapturePreferences.defaultBoxKey)
        XCTAssertFalse(CapturePreferences.defaultBox(in: defaults))

        defaults.removeObject(forKey: CapturePreferences.defaultBoxKey)
        XCTAssertTrue(CapturePreferences.defaultBox(in: defaults))
    }
}

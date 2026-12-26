import XCTest
@testable import Shoubian

@MainActor
final class KeepAwakeQATests: XCTestCase {
    private final class Assertions: KeepAwakeAsserting {
        var nextID: UInt32 = 1
        var active: [UInt32: KeepAwakeMode] = [:]
        var creates: [KeepAwakeMode] = []
        var releases: [UInt32] = []

        func create(_ mode: KeepAwakeMode) throws -> UInt32 {
            creates.append(mode)
            let id = nextID
            nextID += 1
            active[id] = mode
            return id
        }

        func release(_ id: UInt32) throws {
            releases.append(id)
            active.removeValue(forKey: id)
        }

        func isActive(_ id: UInt32, mode: KeepAwakeMode) throws -> Bool {
            throw KeepAwakeIssue.assertionLost
        }
    }

    func testShutdownSynchronouslyReleasesAnActiveSessionAndRejectsRestart() throws {
        let assertions = Assertions()
        let awake = KeepAwake(assertions: assertions, automaticTicks: false)
        awake.toggle()
        let activeID = try XCTUnwrap(assertions.active.keys.first)

        awake.shutdown()

        XCTAssertEqual(assertions.releases, [activeID])
        XCTAssertTrue(assertions.active.isEmpty)
        XCTAssertEqual(awake.state.phase, .idle)
        awake.toggle()
        XCTAssertEqual(assertions.creates.count, 1)
        XCTAssertEqual(awake.state.phase, .idle)
    }

    func testQueryFailureStopsTheHeldAssertionWithoutRecreatingIt() throws {
        let assertions = Assertions()
        let awake = KeepAwake(assertions: assertions, automaticTicks: false)
        awake.toggle()
        let activeID = try XCTUnwrap(assertions.active.keys.first)

        awake.reconcile()

        XCTAssertEqual(assertions.releases, [activeID])
        XCTAssertTrue(assertions.active.isEmpty)
        XCTAssertEqual(awake.state.phase, .idle)
        XCTAssertEqual(assertions.creates.count, 1)
    }
}

import XCTest
@testable import Instrument

/// Exercise the AppKit delegate's synchronous decision without quitting
/// the test host, presenting alerts, writing a session or launching helpers.
final class QuitTests: XCTestCase {
    func testCompletingAFileOperationTakesPriorityOverQuitAndRestart() throws {
        let request = QuitRequest()
        XCTAssertFalse(try request.approve(filesBusy: true, save: {
            XCTFail("Must leave the session intact during file transfer")
            return nil
        }, ask: { _ in .discard }, relaunch: { XCTFail("Unexpected restart") }))
        XCTAssertFalse(request.approved)
        XCTAssertTrue(try request.approve(filesBusy: false, save: { nil }, ask: { _ in .cancel }))
    }

    func testFailedRestartCanBeCancelledThenQuitNormallyAfterSaveAs() throws {
        let request = QuitRequest()
        var log = [String]()
        let approved = try request.approve(filesBusy: false, save: {
            log.append("save")
            return "disk full"
        }, ask: { issue in
            log.append(issue)
            XCTAssertTrue(request.checking)
            return .cancel
        }, relaunch: { log.append("restart") })
        XCTAssertFalse(approved)
        XCTAssertFalse(request.checking)
        XCTAssertFalse(request.approved)
        XCTAssertTrue(try request.approve(filesBusy: false, save: {
            log.append("new save")
            return nil
        }, ask: { _ in .cancel }))
        XCTAssertEqual(log, ["save", "disk full", "new save"])
    }

    func testRetryFinishesBeforeExactlyOneRestartAndLastWindowCallback() throws {
        let request = QuitRequest()
        var log = [String]()
        func attempt() throws -> Bool {
            try request.approve(filesBusy: false, save: {
                log.append("save")
                return log.count == 1 ? "temporary" : nil
            }, ask: { issue in
                log.append(issue)
                return .retry
            }, relaunch: { log.append("restart") })
        }
        XCTAssertTrue(try attempt())
        XCTAssertTrue(try attempt())
        XCTAssertEqual(log, ["save", "temporary", "save", "restart"])
    }

    func testOnlyExplicitDiscardAcceptsFailureAndPreventsAFinalWrite() throws {
        let request = QuitRequest()
        var attempts = 0
        func fail() -> String? {
            attempts += 1
            return "read only"
        }
        XCTAssertTrue(try request.approve(filesBusy: false, save: fail, ask: { _ in
            let nested = try? request.approve(filesBusy: false, save: fail, ask: { _ in .discard })
            XCTAssertEqual(nested, false)
            return .discard
        }))
        XCTAssertTrue(try request.approve(filesBusy: false, save: fail, ask: { _ in .cancel }))
        XCTAssertEqual(attempts, 1)
    }

    func testFailureToStartReplacementKeepsTheSessionAvailable() throws {
        enum Failure: Error { case unavailable }
        let request = QuitRequest()
        XCTAssertThrowsError(try request.approve(filesBusy: false, save: { nil }, ask: { _ in .cancel },
                                                 relaunch: { throw Failure.unavailable }))
        XCTAssertFalse(request.checking)
        XCTAssertFalse(request.approved)
        XCTAssertTrue(try request.approve(filesBusy: false, save: { nil }, ask: { _ in .cancel }))
    }
}

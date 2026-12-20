import XCTest
@testable import QueryNative

/// Ports of TanStack `onlineManager.test.tsx`.
@MainActor
final class TQOnlineManagerTests: XCTestCase {
    func test_TQ_onlineManager_11_listenersFireOncePerChange() {
        let manager = OnlineManager()
        let calls = Recorder<Bool>()
        let subscription = manager.subscribe { calls.append($0) }
        manager.setOnline(false)
        manager.setOnline(false)
        XCTAssertEqual(calls.values, [false])
        manager.setOnline(true)
        manager.setOnline(true)
        XCTAssertEqual(calls.values, [false, true])
        subscription.cancel()
    }
}

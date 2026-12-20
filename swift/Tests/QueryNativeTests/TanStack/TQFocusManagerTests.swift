import XCTest
@testable import QueryNative

/// Ports of TanStack `focusManager.test.tsx`.
@MainActor
final class TQFocusManagerTests: XCTestCase {
    func test_TQ_focusManager_9_listenersFireOnlyOnChange() {
        let manager = FocusManager()
        let calls = Recorder<Bool>()
        let subscription = manager.subscribe { calls.append($0) }
        manager.setFocused(true)
        manager.setFocused(true)
        XCTAssertEqual(calls.values, [], "already focused: no change")
        manager.setFocused(false)
        manager.setFocused(false)
        XCTAssertEqual(calls.values, [false])
        manager.setFocused(true)
        manager.setFocused(true)
        XCTAssertEqual(calls.values, [false, true])
        subscription.cancel()
    }
}

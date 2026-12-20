import XCTest
@testable import QueryNative

/// A subscribable that counts its hooks (TanStack `subscribable.test.tsx`).
@MainActor
final class SubscribableTest: Subscribable<Void> {
    var subscribeCount = 0
    var unsubscribeCount = 0
    override func onSubscribe() { subscribeCount += 1 }
    override func onUnsubscribe() { unsubscribeCount += 1 }
}

/// Wave 3 ports of TanStack `focusManager`, `onlineManager`, `subscribable` and `notifyManager` tests.
@MainActor
final class TQManagersWave3Tests: XCTestCase {
    // MARK: focusManager

    func test_TQ_focusManager_1_replacingEventListenerRunsPreviousCleanup() {
        let manager = FocusManager()
        let removed = Recorder<Int>()
        manager.setEventListener { _ in { removed.append(1) } }
        manager.setEventListener { _ in { removed.append(2) } }
        XCTAssertEqual(removed.values, [1])
    }

    func test_TQ_focusManager_2_setupGetsSetFocused() async {
        let clock = ManualQueryClock()
        let manager = FocusManager(isFocused: false)
        let count = Counter()
        manager.setEventListener { setFocused in
            _ = Task {
                try await clock.sleep(milliseconds: 20)
                count.increment()
                setFocused(true)
            }
            return nil
        }
        await waitForSleepers(clock, 1)
        await clock.advance(by: 20)
        XCTAssertEqual(count.value, 1)
        XCTAssertTrue(manager.isFocused)
    }

    func test_TQ_focusManager_7_cleanupRunsWhenLastListenerLeaves() {
        let manager = FocusManager()
        let added = Counter()
        let removed = Counter()
        manager.setEventListener { _ in
            added.increment()
            return { removed.increment() }
        }
        let first = manager.subscribe { _ in }
        let second = manager.subscribe { _ in }
        XCTAssertEqual(added.value, 1)
        first.cancel()
        XCTAssertEqual(removed.value, 0)
        second.cancel()
        XCTAssertEqual(removed.value, 1)
    }

    func test_TQ_focusManager_8_setupKeptAfterLastListenerLeaves() {
        let manager = FocusManager()
        let setups = Counter()
        manager.setEventListener { _ in
            setups.increment()
            return {}
        }
        let first = manager.subscribe { _ in }
        XCTAssertEqual(setups.value, 1)
        first.cancel()
        let second = manager.subscribe { _ in }
        XCTAssertEqual(setups.value, 2)
        second.cancel()
    }

    // MARK: onlineManager

    func test_TQ_onlineManager_3_setupGetsSetOnline() async {
        let clock = ManualQueryClock()
        let manager = OnlineManager()
        let count = Counter()
        manager.setEventListener { setOnline in
            _ = Task {
                try await clock.sleep(milliseconds: 20)
                count.increment()
                setOnline(false)
            }
            return nil
        }
        await waitForSleepers(clock, 1)
        await clock.advance(by: 20)
        XCTAssertEqual(count.value, 1)
        XCTAssertFalse(manager.isOnline)
    }

    func test_TQ_onlineManager_4_replacingEventListenerRunsPreviousCleanup() {
        let manager = OnlineManager()
        let removed = Recorder<Int>()
        manager.setEventListener { _ in { removed.append(1) } }
        manager.setEventListener { _ in { removed.append(2) } }
        XCTAssertEqual(removed.values, [1])
    }

    func test_TQ_onlineManager_8_cleanupRunsWhenLastListenerLeaves() {
        let manager = OnlineManager()
        let added = Counter()
        let removed = Counter()
        manager.setEventListener { _ in
            added.increment()  // online
            added.increment()  // offline
            return {
                removed.increment()
                removed.increment()
            }
        }
        let first = manager.subscribe { _ in }
        let second = manager.subscribe { _ in }
        XCTAssertEqual(added.value, 2)
        first.cancel()
        XCTAssertEqual(removed.value, 0)
        second.cancel()
        XCTAssertEqual(removed.value, 2)
    }

    func test_TQ_onlineManager_9_setupKeptAfterLastListenerLeaves() {
        let manager = OnlineManager()
        let setups = Counter()
        manager.setEventListener { _ in
            setups.increment()
            return {}
        }
        let first = manager.subscribe { _ in }
        XCTAssertEqual(setups.value, 1)
        first.cancel()
        let second = manager.subscribe { _ in }
        XCTAssertEqual(setups.value, 2)
        second.cancel()
    }

    // MARK: subscribable

    func test_TQ_subscribable_1_onSubscribeRunsWhenListenerSubscribes() {
        let subscribable = SubscribableTest()
        subscribable.subscribe { _ in }
        XCTAssertEqual(subscribable.subscribeCount, 1)
        XCTAssertEqual(subscribable.unsubscribeCount, 0)
    }

    func test_TQ_subscribable_2_onSubscribeRunsOncePerSubscribe() {
        let subscribable = SubscribableTest()
        subscribable.subscribe { _ in }
        subscribable.subscribe { _ in }
        XCTAssertEqual(subscribable.subscribeCount, 2)
    }

    func test_TQ_subscribable_3_onUnsubscribeRunsWhenListenerLeaves() {
        let subscribable = SubscribableTest()
        let subscription = subscribable.subscribe { _ in }
        subscription.cancel()
        XCTAssertEqual(subscribable.unsubscribeCount, 1)
    }

    func test_TQ_subscribable_4_noListenersAtStart() {
        XCTAssertFalse(SubscribableTest().hasListeners)
    }

    func test_TQ_subscribable_5_hasListenersWhileSubscribed() {
        let subscribable = SubscribableTest()
        subscribable.subscribe { _ in }
        XCTAssertTrue(subscribable.hasListeners)
    }

    func test_TQ_subscribable_6_noListenersAfterLastLeaves() {
        let subscribable = SubscribableTest()
        let subscription = subscribable.subscribe { _ in }
        subscription.cancel()
        XCTAssertFalse(subscribable.hasListeners)
    }

    func test_TQ_subscribable_7_hasListenersWhileOneRemains() {
        let subscribable = SubscribableTest()
        let first = subscribable.subscribe { _ in }
        subscribable.subscribe { _ in }
        first.cancel()
        XCTAssertTrue(subscribable.hasListeners)
    }

    // MARK: notifyManager

    func test_TQ_notifyManager_1_scheduleRunsCallbackWithDefaultScheduler() {
        let manager = NotifyManager()
        let calls = Counter()
        manager.schedule { calls.increment() }
        XCTAssertEqual(calls.value, 1)
    }

    func test_TQ_notifyManager_2_nestedBatchesRunEachCallbackOnce() {
        let manager = NotifyManager()
        let level1 = Counter()
        let level2 = Counter()
        let scheduled = Counter()
        manager.batch {
            level1.increment()
            manager.batch {
                level2.increment()
                manager.schedule { scheduled.increment() }
            }
            XCTAssertEqual(scheduled.value, 0, "flushed after the outer batch")
        }
        XCTAssertEqual(level1.value, 1)
        XCTAssertEqual(level2.value, 1)
        XCTAssertEqual(scheduled.value, 1)
    }

    func test_TQ_notifyManager_3_customSchedulerDecidesWhenToFlush() {
        let manager = NotifyManager()
        let schedulerCalls = Counter()
        var queued: [@MainActor () -> Void] = []
        let notified = Counter()
        manager.setScheduler { work in
            schedulerCalls.increment()
            queued.append(work)
        }
        manager.setNotifyFunction { _ in notified.increment() }
        manager.batch { manager.schedule {} }
        XCTAssertEqual(schedulerCalls.value, 1)
        XCTAssertEqual(notified.value, 0)
        queued.forEach { $0() }
        XCTAssertEqual(notified.value, 1)
    }

    func test_TQ_notifyManager_4_flushesWhenBatchThrows() {
        struct Foo: Error {}
        let manager = NotifyManager()
        let notified = Counter()
        manager.setNotifyFunction { _ in notified.increment() }
        try? manager.batch {
            manager.schedule {}
            throw Foo()
        }
        XCTAssertEqual(notified.value, 1)
    }

    func test_TQ_notifyManager_5_customBatchNotifyFunction() {
        let manager = NotifyManager()
        let batchCalls = Counter()
        let first = Counter()
        let second = Counter()
        manager.setBatchNotifyFunction { flush in
            batchCalls.increment()
            flush()
        }
        manager.batch {
            manager.schedule { first.increment() }
            manager.schedule { second.increment() }
        }
        XCTAssertEqual(batchCalls.value, 1)
        XCTAssertEqual(first.value, 1)
        XCTAssertEqual(second.value, 1)
    }

    func test_TQ_notifyManager_6_batchCallsSchedulesWithArguments() {
        let manager = NotifyManager()
        let received = Recorder<String>()
        let batched = manager.batchCalls { (arguments: (Int, String)) in received.append("\(arguments.0) \(arguments.1)") }
        batched((1, "test"))
        XCTAssertEqual(received.values, ["1 test"])
    }
}

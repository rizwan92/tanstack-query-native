import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Holds the latest observer a `MutationProbe` rendered (the test's "button").
@MainActor
private final class UMRef<T: AnyObject> {
    var value: T?
}

/// Renders an observable text value (React `useState` shown on screen) into a log.
private struct UMTextProbe: View {
    let text: Props<String>
    let log: RenderLog<String>

    var body: some View {
        Driven(props: text) { value in
            let _ = log.append(value)
            Text(verbatim: value)
        }
    }
}

/// Ports of react-query `useMutation.test.tsx` (commit 40991b1) to `@Mutation`.
@MainActor
final class RQUseMutationTests: XCTestCase {
    func test_RQ_useMutation_1_shouldBeAbleToResetData() async {
        let env = SUIEnv()
        let ref = UMRef<MutationObserver<String, Void, Void>>()
        let log = RenderLog<String>()
        let host = await env.mount {
            MutationProbe(MutationOptions<String, Void, Void>(mutationFn: { _, _ in "mutation" })) {
                ref.value = $0
                log.append($0.data ?? "empty")
            }
        }
        XCTAssertEqual(log.last, "empty")
        ref.value?.mutate(())
        await waitUntil("data", host: host) { log.last == "mutation" }
        ref.value?.reset()
        await host.render()
        XCTAssertEqual(log.last, "empty")
        XCTAssertEqual(log.distinct { $0 }, ["empty", "mutation", "empty"])
    }

    func test_RQ_useMutation_2_shouldBeAbleToResetError() async {
        let env = SUIEnv()
        let ref = UMRef<MutationObserver<String, Void, Void>>()
        let log = RenderLog<String?>()
        let host = await env.mount {
            MutationProbe(MutationOptions<String, Void, Void>(mutationFn: { _, _ in
                throw TestError("Expected mock error. All is well!")
            })) {
                ref.value = $0
                log.append(($0.error as? TestError)?.message)
            }
        }
        XCTAssertEqual(log.last, .some(nil))
        ref.value?.mutate(())
        await waitUntil("error", host: host) { log.last == "Expected mock error. All is well!" }
        ref.value?.reset()
        await host.render()
        XCTAssertEqual(log.last, .some(nil))
    }

    func test_RQ_useMutation_14_shouldSetFailureReasonAndFailureCountOnMultipleMutateCalls() async {
        let env = SUIEnv()
        let calls = Counter()
        let clock = env.clock
        let ref = UMRef<MutationObserver<Int, Int, Void>>()
        let log = RenderLog<String>()
        let host = await env.mount {
            MutationProbe(MutationOptions<Int, Int, Void>(mutationFn: { value, _ in
                if calls.increment() == 1 { throw TestError("Error test Jonas") }
                try await clock.sleep(milliseconds: 10)
                return value
            })) { mutation in
                ref.value = mutation
                let state = mutation.state
                log.append(
                    "\(state.data.map(String.init) ?? "-")/\(state.status)/\(state.failureCount)/"
                        + "\((state.failureReason as? TestError)?.message ?? "null")"
                )
            }
        }
        XCTAssertEqual(log.last, "-/idle/0/null")
        ref.value?.mutate(1)
        await waitUntil("error", host: host) { ref.value?.status == .error }
        XCTAssertEqual(log.last, "-/error/1/Error test Jonas")
        ref.value?.mutate(2)
        await host.render()
        XCTAssertEqual(ref.value?.status, .pending)
        XCTAssertEqual(log.last, "-/pending/0/null")
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "2/success/0/null")
    }

    func test_RQ_useMutation_30_shouldOptimisticallyGoToPausedStateIfOffline() async {
        let env = SUIEnv()
        env.online.setOnline(false)
        let calls = Counter()
        let clock = env.clock
        let ref = UMRef<MutationObserver<Int, String, Void>>()
        let log = RenderLog<String>()
        let host = await env.mount {
            MutationProbe(MutationOptions<Int, String, Void>(mutationFn: { _, _ in
                let count = calls.increment()
                try await clock.sleep(milliseconds: 10)
                return count
            })) { mutation in
                ref.value = mutation
                log.append("\(mutation.data.map(String.init) ?? "null")/\(mutation.status)/\(mutation.isPaused)")
            }
        }
        XCTAssertEqual(log.last, "null/idle/false")
        ref.value?.mutate("todo")
        await host.render()
        XCTAssertEqual(log.last, "null/pending/true")
        // No intermediate pending + not paused frame: the mutation never started.
        XCTAssertEqual(Array(log.distinct { $0 }.prefix(2)), ["null/idle/false", "null/pending/true"])
        XCTAssertEqual(calls.value, 0)
        env.online.setOnline(true)
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "1/success/false")
    }

    func test_RQ_useMutation_31_shouldBeAbleToRetryAMutationWhenOnline() async {
        let env = SUIEnv()
        env.online.setOnline(false)
        let key: QueryKey = ["retry-online"]
        let calls = Counter()
        let clock = env.clock
        let ref = UMRef<MutationObserver<String, String, Void>>()
        let log = RenderLog<String>()
        let host = await env.mount {
            MutationProbe(MutationOptions<String, String, Void>(
                mutationKey: key,
                mutationFn: { _, _ in
                    try await clock.sleep(milliseconds: 10)
                    let count = calls.increment()
                    if count > 1 { return "data\(count)" }
                    throw TestError("oops")
                },
                retry: 1, retryDelay: .fixed(5), networkMode: .offlineFirst
            )) { mutation in
                ref.value = mutation
                log.append("\(mutation.status)/\(mutation.isPaused)/\(mutation.data ?? "null")")
            }
        }
        XCTAssertEqual(log.last, "idle/false/null")
        ref.value?.mutate("todo")
        await host.render()
        await env.advance(16, host: host)
        XCTAssertEqual(log.last, "pending/true/null", "offlineFirst: the first attempt ran, the retry waits paused")
        let cached = env.client.mutationCache.findAll(MutationFilters(mutationKey: key))
        XCTAssertEqual(cached.count, 1)
        let paused = cached.first?.anyState
        XCTAssertEqual(paused?.status, .pending)
        XCTAssertEqual(paused?.isPaused, true)
        XCTAssertEqual(paused?.failureCount, 1)
        XCTAssertEqual((paused?.failureReason as? TestError)?.message, "oops")
        env.online.setOnline(true)
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "success/false/data2")
        let done = env.client.mutationCache.findAll(MutationFilters(mutationKey: key)).first?.anyState
        XCTAssertEqual(done?.status, .success)
        XCTAssertEqual(done?.isPaused, false)
        XCTAssertEqual(done?.failureCount, 0)
        XCTAssertNil(done?.failureReason)
        XCTAssertEqual(done?.data as? String, "data2")
    }

    func test_RQ_useMutation_32_shouldNotChangeStateIfUnmounted() async {
        let env = SUIEnv()
        let clock = env.clock
        let ref = UMRef<MutationObserver<Void, Void, Void>>()
        let log = RenderLog<MutationStatus>()
        let host = await env.mount {
            MutationProbe(MutationOptions<Void, Void, Void>(mutationFn: { _, _ in
                try await clock.sleep(milliseconds: 10)
            })) {
                ref.value = $0
                log.append($0.status)
            }
        }
        ref.value?.mutate(())
        await host.render()
        XCTAssertEqual(log.distinct { $0 }, [.idle, .pending])
        let rendersBefore = log.count
        ref.value = nil
        host.unmount()
        await host.render()
        XCTAssertEqual(env.client.mutationCache.getAll().first?.status, .pending)
        await env.advance(11, host: host)
        XCTAssertEqual(env.client.mutationCache.getAll().first?.status, .success)
        XCTAssertEqual(log.count, rendersBefore, "an unmounted view does not render the new state")
        XCTAssertEqual(log.distinct { $0 }, [.idle, .pending])
    }

    func test_RQ_useMutation_40_shouldCallCacheCallbacksWhenUnmounted() async {
        let env = SUIEnv()
        let clock = env.clock
        let key: QueryKey = ["unmounted-callbacks"]
        let count = Counter()
        let onSuccess = Counter(), onSettled = Counter(), onSuccessMutate = Counter(), onSettledMutate = Counter()
        let show = Props(true)
        let ref = UMRef<MutationObserver<Int, String, Void>>()
        let log = RenderLog<String>()
        let options = MutationOptions<Int, String, Void>(
            mutationKey: key,
            mutationFn: { _, _ in
                let value = count.increment()
                try await clock.sleep(milliseconds: 10)
                return value
            },
            onSuccess: { _, _, _, _ in onSuccess.increment() },
            onSettled: { _, _, _, _, _ in onSettled.increment() },
            gcTime: 0
        )
        let host = await env.mount {
            Driven(props: show) { show in
                if show {
                    MutationProbe(options) { mutation in
                        ref.value = mutation
                        log.append("\(mutation.data.map(String.init) ?? "null")/\(mutation.status)/\(mutation.isPaused)")
                    }
                }
            }
        }
        XCTAssertEqual(log.last, "null/idle/false")
        ref.value?.mutate(
            "todo",
            onSuccess: { _, _, _ in onSuccessMutate.increment() },
            onSettled: { _, _, _, _ in onSettledMutate.increment() }
        )
        ref.value = nil
        show.value = false
        await host.render()
        await env.advance(10, host: host)
        await env.advance(1, host: host)
        XCTAssertEqual(env.client.mutationCache.findAll(MutationFilters(mutationKey: key)).count, 0)
        XCTAssertEqual(count.value, 1)
        XCTAssertEqual(onSuccess.value, 1)
        XCTAssertEqual(onSettled.value, 1)
        XCTAssertEqual(onSuccessMutate.value, 0)
        XCTAssertEqual(onSettledMutate.value, 0)
    }

    private struct UMUser: Sendable {
        let id: String
        let name: String
    }

    func test_RQ_useMutation_46_shouldChainMutateAsyncCallsSequentially() async {
        let env = SUIEnv()
        let clock = env.clock
        let create = UMRef<MutationObserver<UMUser, String, Void>>()
        let update = UMRef<MutationObserver<String, String, Void>>()
        let result = Props("idle")
        let log = RenderLog<String>()
        let host = await env.mount {
            VStack {
                MutationProbe(MutationOptions<UMUser, String, Void>(mutationFn: { name, _ in
                    try await clock.sleep(milliseconds: 10)
                    return UMUser(id: "1", name: name)
                })) { create.value = $0 }
                MutationProbe(MutationOptions<String, String, Void>(mutationFn: { userID, _ in
                    try await clock.sleep(milliseconds: 10)
                    return "profile updated for \(userID)"
                })) { update.value = $0 }
                UMTextProbe(text: result, log: log)
            }
        }
        guard let createUser = create.value, let updateProfile = update.value else {
            return XCTFail("mutations not installed")
        }
        Task {
            do {
                let user = try await createUser.mutateAsync("John")
                let profile = try await updateProfile.mutateAsync(user.id)
                result.value = profile
            } catch {
                result.value = "unexpected: \(error)"
            }
        }
        await host.render()
        await env.advance(10, host: host)
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "profile updated for 1")
    }

    func test_RQ_useMutation_47_shouldHandleErrorInChainedMutateAsyncCalls() async {
        let env = SUIEnv()
        let clock = env.clock
        let create = UMRef<MutationObserver<UMUser, String, Void>>()
        let update = UMRef<MutationObserver<String, String, Void>>()
        let result = Props("idle")
        let log = RenderLog<String>()
        let host = await env.mount {
            VStack {
                MutationProbe(MutationOptions<UMUser, String, Void>(mutationFn: { _, _ in
                    try await clock.sleep(milliseconds: 10)
                    throw TestError("create failed")
                })) { create.value = $0 }
                MutationProbe(MutationOptions<String, String, Void>(mutationFn: { userID, _ in
                    try await clock.sleep(milliseconds: 10)
                    return "profile updated for \(userID)"
                })) { update.value = $0 }
                UMTextProbe(text: result, log: log)
            }
        }
        guard let createUser = create.value, let updateProfile = update.value else {
            return XCTFail("mutations not installed")
        }
        Task {
            do {
                let user = try await createUser.mutateAsync("John")
                result.value = try await updateProfile.mutateAsync(user.id)
            } catch {
                result.value = "error: \((error as? TestError)?.message ?? "\(error)")"
            }
        }
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "error: create failed")
        XCTAssertEqual(updateProfile.status, .idle)
    }

    private func submitOptions(_ clock: ManualQueryClock) -> MutationOptions<String, Bool, Void> {
        MutationOptions<String, Bool, Void>(mutationFn: { shouldFail, _ in
            try await clock.sleep(milliseconds: 10)
            if shouldFail { throw TestError("submission failed") }
            return "submitted successfully"
        }, retry: 0)
    }

    private func submit(shouldFail: Bool) async -> RenderLog<String> {
        let env = SUIEnv()
        let ref = UMRef<MutationObserver<String, Bool, Void>>()
        let message = Props("idle")
        let log = RenderLog<String>()
        let host = await env.mount {
            VStack {
                MutationProbe(submitOptions(env.clock)) { ref.value = $0 }
                UMTextProbe(text: message, log: log)
            }
        }
        ref.value?.mutate(
            shouldFail,
            onSuccess: { result, _, _ in message.value = "success: \(result)" },
            onError: { error, _, _ in message.value = "error: \((error as? TestError)?.message ?? "")" }
        )
        await host.render()
        await env.advance(11, host: host)
        return log
    }

    func test_RQ_useMutation_48_shouldSetSuccessMessageFromMutateCallbacksWhenMutationSucceeds() async {
        let log = await submit(shouldFail: false)
        XCTAssertEqual(log.last, "success: submitted successfully")
        XCTAssertEqual(log.distinct { $0 }, ["idle", "success: submitted successfully"])
    }

    func test_RQ_useMutation_49_shouldSetErrorMessageFromMutateCallbacksWhenMutationFails() async {
        let log = await submit(shouldFail: true)
        XCTAssertEqual(log.last, "error: submission failed")
        XCTAssertEqual(log.distinct { $0 }, ["idle", "error: submission failed"])
    }

    func test_RQ_useMutation_50_shouldHandleConditionalErrorWithRetryUsingMutate() async {
        let env = SUIEnv()
        let clock = env.clock
        let attempt = Counter()
        let ref = UMRef<MutationObserver<String, Void, Void>>()
        let message = Props("idle")
        let log = RenderLog<String>()
        let host = await env.mount {
            VStack {
                MutationProbe(MutationOptions<String, Void, Void>(mutationFn: { _, _ in
                    try await clock.sleep(milliseconds: 10)
                    if attempt.increment() < 2 { throw TestError("temporary failure") }
                    return "success"
                }, retry: 0)) { ref.value = $0 }
                UMTextProbe(text: message, log: log)
            }
        }
        let submit = {
            ref.value?.mutate(
                (),
                onSuccess: { result, _, _ in message.value = "result: \(result)" },
                onError: { _, _, _ in message.value = "failed, retrying..." }
            )
        }
        submit()
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "failed, retrying...")
        submit()
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "result: success")
    }

    private func optimisticDelete(fail: Bool) async -> (items: RenderLog<String>, message: RenderLog<String>, advance: () async -> Void, delete: (String) -> Void, host: ViewHost) {
        let env = SUIEnv()
        let clock = env.clock
        let items = Props(["item1", "item2", "item3"])
        let message = Props("none")
        let itemsText = Props("item1, item2, item3")
        let ref = UMRef<MutationObserver<String, String, [String]>>()
        let itemsLog = RenderLog<String>()
        let messageLog = RenderLog<String>()
        let options = MutationOptions<String, String, [String]>(
            mutationFn: { item, _ in
                try await clock.sleep(milliseconds: 10)
                if fail { throw TestError("Failed to delete \(item)") }
                return item
            },
            onMutate: { item, _ in
                let previous = items.value
                items.value.removeAll { $0 == item }
                itemsText.value = items.value.joined(separator: ", ")
                return previous
            },
            onSuccess: { deleted, _, _, _ in message.value = "deleted: \(deleted)" },
            onError: { _, _, previous, _ in
                message.value = "rollback"
                if let previous {
                    items.value = previous
                    itemsText.value = previous.joined(separator: ", ")
                }
            },
            retry: 0
        )
        let host = await env.mount {
            VStack {
                MutationProbe(options) { ref.value = $0 }
                UMTextProbe(text: itemsText, log: itemsLog)
                UMTextProbe(text: message, log: messageLog)
            }
        }
        return (itemsLog, messageLog, { await env.advance(11, host: host) }, { ref.value?.mutate($0) }, host)
    }

    func test_RQ_useMutation_51_shouldSupportOptimisticUpdateOnSuccess() async {
        let page = await optimisticDelete(fail: false)
        XCTAssertEqual(page.items.last, "item1, item2, item3")
        XCTAssertEqual(page.message.last, "none")
        page.delete("item2")
        await page.host.render()
        XCTAssertEqual(page.items.last, "item1, item3", "optimistic update: item2 removed at once")
        XCTAssertEqual(page.message.last, "none")
        await page.advance()
        XCTAssertEqual(page.items.last, "item1, item3")
        XCTAssertEqual(page.message.last, "deleted: item2")
    }

    func test_RQ_useMutation_52_shouldSupportOptimisticUpdateAndRollbackOnError() async {
        let page = await optimisticDelete(fail: true)
        XCTAssertEqual(page.items.last, "item1, item2, item3")
        page.delete("item2")
        await page.host.render()
        XCTAssertEqual(page.items.last, "item1, item3", "optimistic update: item2 removed at once")
        await page.advance()
        XCTAssertEqual(page.items.last, "item1, item2, item3", "rolled back")
        XCTAssertEqual(page.message.last, "rollback")
        XCTAssertEqual(page.items.distinct { $0 }, ["item1, item2, item3", "item1, item3", "item1, item2, item3"])
    }
}

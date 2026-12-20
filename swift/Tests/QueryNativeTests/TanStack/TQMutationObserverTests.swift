import XCTest
@testable import QueryNative

/// Ports of TanStack `mutationObserver.test.tsx`.
@MainActor
final class TQMutationObserverTests: XCTestCase {
    private func echo(_ env: TestEnv, key: QueryKey? = nil, delay: Int64) -> MutationObserver<String, String, Void> {
        let clock = env.clock
        return MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationKey: key,
            mutationFn: { text, _ in
                try await clock.sleep(milliseconds: delay)
                return text
            }
        ))
    }

    func test_TQ_mutationObserver_3_resubscribingReattachesToInFlightMutation() async {
        let env = TestEnv()
        let observer = echo(env, delay: 20)
        let first = observer.subscribe { _ in }
        observer.mutate("input")
        first.cancel()
        let calls = Recorder<MutationState<String, String, Void>>()
        let second = observer.subscribe { calls.append($0) }
        await waitForSleepers(env.clock, 1)
        await env.advance(20)
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(observer.data, "input")
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls.last?.status, .success)
        second.cancel()
    }

    func test_TQ_mutationObserver_4_resubscribingPicksUpSettledMutation() async {
        let env = TestEnv()
        let observer = echo(env, delay: 20)
        let first = observer.subscribe { _ in }
        observer.mutate("input")
        first.cancel()
        await waitForSleepers(env.clock, 1)
        await env.advance(20)
        await settle()
        let second = observer.subscribe { _ in }
        XCTAssertEqual(observer.status, .success)
        XCTAssertEqual(observer.data, "input")
        second.cancel()
    }

    func test_TQ_mutationObserver_6_changingMutationKeyResetsObserver() async {
        let env = TestEnv()
        let observer = echo(env, key: ["k", "1"], delay: 5)
        let subscription = observer.subscribe { _ in }
        observer.mutate("input")
        await waitForSleepers(env.clock, 1)
        await env.advance(5)
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(observer.data, "input")
        observer.setOptions(MutationOptions(mutationKey: ["k", "2"]))
        XCTAssertEqual(observer.status, .idle)
        subscription.cancel()
    }

    func test_TQ_mutationObserver_18_mutateInsideOnSuccessKeepsFirstOnSettled() async {
        let env = TestEnv()
        let settledFirst = Recorder<Int?>()
        let settledSecond = Recorder<Int?>()
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(mutationFn: { value, _ in value }))
        let subscription = observer.subscribe { _ in }
        observer.mutate(1, onSuccess: { _, _, _ in
            observer.mutate(2, onSettled: { data, error, variables, _ in
                XCTAssertNil(error)
                XCTAssertEqual(variables, 2)
                settledSecond.append(data)
            })
        }, onSettled: { data, error, variables, _ in
            XCTAssertNil(error)
            XCTAssertEqual(variables, 1)
            settledFirst.append(data)
        })
        await waitUntil { settledSecond.count == 1 }
        XCTAssertEqual(settledFirst.values, [1])
        XCTAssertEqual(settledSecond.values, [2])
        subscription.cancel()
    }

    func test_TQ_mutationObserver_19_mutateInsideOnErrorKeepsFirstOnSettled() async {
        let env = TestEnv()
        let settledFirst = Recorder<String>()
        let settledSecond = Recorder<Int?>()
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(mutationFn: { value, _ in
            if value == 1 { throw TestError("error") }
            return value
        }))
        let subscription = observer.subscribe { _ in }
        observer.mutate(1, onError: { _, _, _ in
            observer.mutate(2, onSettled: { data, error, variables, _ in
                XCTAssertNil(error)
                XCTAssertEqual(variables, 2)
                settledSecond.append(data)
            })
        }, onSettled: { data, error, variables, _ in
            XCTAssertNil(data)
            XCTAssertEqual(variables, 1)
            settledFirst.append((error as? TestError)?.message ?? "?")
        })
        await waitUntil { settledSecond.count == 1 }
        XCTAssertEqual(settledFirst.values, ["error"])
        XCTAssertEqual(settledSecond.values, [2])
        subscription.cancel()
    }
}

import XCTest
@testable import QueryNative

/// Ports of TanStack `mutationCache.test.tsx`.
@MainActor
final class TQMutationCacheTests: XCTestCase {
    /// `onMutate` is async here, so "synchronously" becomes: it runs at once, before the mutation waits for
    /// its scope or the network (D05).
    func test_TQ_mutationCache_7_onMutateRunsBeforeAnyScheduling() async {
        let env = TestEnv()
        let states = Recorder<String>()
        env.online.setOnline(false)
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, String, String>(
            mutationKey: ["k"],
            mutationFn: { _, _ in 5 },
            onMutate: { _, _ in
                states.append("onMutate")
                return "context"
            }
        ))
        observer.mutate("vars")
        await settle()
        XCTAssertEqual(states.values, ["onMutate"])
        XCTAssertTrue(observer.isPaused)
        XCTAssertEqual(observer.state.context, "context")
        env.online.setOnline(true)
        await waitUntil { observer.isSuccess }
    }
}

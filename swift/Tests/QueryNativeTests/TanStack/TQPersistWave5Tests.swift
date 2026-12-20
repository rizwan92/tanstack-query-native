import Foundation
import XCTest
@testable import QueryNative

/// Ports of TanStack rows outside `hydration.test.tsx` that needed Wave 5 (restored mutations, hydration,
/// the `persister` option, `isRestoring`).
@MainActor
final class TQPersistWave5Tests: XCTestCase {
    // MARK: mutation.test.tsx

    func test_TQ_mutation_5_restoredMutationResumes() async throws {
        let env = TestEnv()
        let clock = env.clock
        let onMutate = Counter()
        let successes = Recorder<String>()
        let settled = Recorder<String>()
        env.client.setMutationDefaults(["todo"], MutationDefaults(mutationFn: { text, _ in
            try await clock.sleep(milliseconds: 10)
            return text
        }))
        var restored = MutationState<String, String, String>()
        restored.context = "todo"
        restored.failureCount = 1
        restored.failureReason = TestError("err")
        restored.isPaused = true
        restored.status = .pending
        restored.variables = "todo"
        restored.submittedAt = 1
        // TanStack puts the hooks in `setMutationDefaults`; Swift defaults are untyped, so they go on the options.
        let mutation = env.client.mutationCache.build(MutationOptions<String, String, String>(
            mutationKey: ["todo"],
            onMutate: { _, _ in onMutate.increment(); return "new" },
            onSuccess: { data, variables, context, fnContext in
                successes.append("\(data) \(variables) \(context ?? "nil") \(fnContext.mutationKey!)")
            },
            onSettled: { data, error, variables, context, _ in
                settled.append("\(data ?? "nil") \(error == nil ? "nil" : "error") \(variables) \(context ?? "nil")")
            }
        ), state: restored)
        XCTAssertEqual(mutation.state.status, .pending)
        XCTAssertTrue(mutation.state.isPaused)
        XCTAssertEqual(mutation.state.failureCount, 1)
        XCTAssertEqual(mutation.state.context, "todo")
        XCTAssertEqual(mutation.state.submittedAt, 1)

        let resumed = Box(false)
        let resume = Task {
            await env.client.resumePausedMutations()
            resumed.value = true
        }
        await waitUntil { !mutation.state.isPaused }
        XCTAssertFalse(mutation.state.isPaused)
        XCTAssertEqual(mutation.state.status, .pending)
        XCTAssertEqual(mutation.state.failureCount, 1)
        XCTAssertEqual(mutation.state.variables, "todo")
        await drive(clock) { resumed.value }
        await resume.value
        XCTAssertEqual(mutation.state.status, .success)
        XCTAssertEqual(mutation.state.data, "todo")
        XCTAssertEqual(mutation.state.context, "todo")
        XCTAssertEqual(mutation.state.failureCount, 0)
        XCTAssertNil(mutation.state.failureReason)
        XCTAssertEqual(mutation.state.submittedAt, 1)
        XCTAssertEqual(onMutate.value, 0)
        XCTAssertEqual(successes.values, ["todo todo todo [\"todo\"]"])
        XCTAssertEqual(settled.values, ["todo nil todo todo"])
    }

    func test_TQ_mutation_34_restoredPausedMutationContinues() async throws {
        let env = TestEnv()
        let clock = env.clock
        let calls = Counter()
        var restored = MutationState<String, Void, Void>()
        restored.isPaused = true
        restored.status = .pending
        restored.submittedAt = clock.now()
        let mutation = env.client.mutationCache.build(MutationOptions<String, Void, Void>(mutationFn: { _, _ in
            calls.increment()
            try await clock.sleep(milliseconds: 10)
            return "data"
        }), state: restored)
        let done = Box(false)
        let continued = Task {
            defer { done.value = true }
            return try await mutation.continue()
        }
        await drive(clock) { done.value }
        let data = try await continued.value
        XCTAssertEqual(data, "data")
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual(mutation.state.status, .success)
    }

    // MARK: query.test.tsx

    func test_TQ_query_15_hydratedQueryResetsToDefaultState() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "string" }))
        let target = hydrationClient(env.clock)
        hydrate(target, dehydrate(env.client))
        XCTAssertEqual(target.getQueryData(["k"], as: String.self), "string")
        await target.resetQueries(["k"], exact: true)
        XCTAssertNil(target.getQueryData(["k"], as: String.self))
    }

    func test_TQ_query_49_persisterProvidesData() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data" }, persister: { _, _ in "persisted data" }
        ))
        XCTAssertEqual(env.client.getQueryData(["k"], as: String.self), "persisted data")
    }

    // MARK: queryClient.test.tsx

    func test_TQ_queryClient_11_persisterDefaultsNetworkModeToOfflineFirst() {
        let client = QueryClient(
            defaultOptions: DefaultOptions(queries: QueryDefaults(persister: { queryFn, context in try await queryFn(context) })),
            clock: ManualQueryClock()
        )
        XCTAssertEqual(client.defaultQueryOptions(QueryOptions<String>(queryKey: ["k"])).networkMode, .offlineFirst)
    }

    func test_TQ_queryClient_13_explicitNetworkModeWinsOverPersister() {
        let client = QueryClient(
            defaultOptions: DefaultOptions(queries: QueryDefaults(
                networkMode: .always, persister: { queryFn, context in try await queryFn(context) }
            )),
            clock: ManualQueryClock()
        )
        XCTAssertEqual(client.defaultQueryOptions(QueryOptions<String>(queryKey: ["k"])).networkMode, .always)
    }

    func test_TQ_queryClient_155_restoredPausedMutationResumesOnReconnect() async {
        let env = TestEnv()
        env.online.setOnline(false)
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Void, Void>(
            mutationFn: { _, _ in 1 }
        ))
        observer.mutate(())
        XCTAssertTrue(observer.isPaused)
        let state = dehydrate(env.client)

        let client = QueryClient(
            defaultOptions: DefaultOptions(mutations: MutationDefaults(mutationFn: { _, _ in 1 })),
            clock: env.clock, onlineManager: env.online
        )
        client.mount()
        hydrate(client, state)
        XCTAssertEqual(client.mutationCache.getAll().first?.isPaused, true, "still paused: offline")
        await client.resumePausedMutations()
        XCTAssertEqual(client.mutationCache.getAll().first?.isPaused, true, "offline: resume does nothing (D33)")
        env.online.setOnline(true)
        await waitUntil { client.mutationCache.getAll().first?.status == .success }
        XCTAssertEqual(client.mutationCache.getAll().first?.status, .success)
        client.unmount()
    }

    // MARK: infiniteQueryBehavior.test.tsx

    func test_TQ_infiniteQueryBehavior_10_persisterWrapsInfiniteFetch() async {
        let env = TestEnv()
        let calls = Counter()
        let observer = InfiniteQueryObserver(client: env.client, options: InfiniteQueryOptions<Int, Int>(
            queryKey: ["k"], initialPageParam: 1, getNextPageParam: { last, _, _, _ in last + 1 },
            persister: { queryFn, context in
                calls.increment()
                return try await queryFn(context)
            },
            queryFn: { $0.pageParam }
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual(observer.result.data?.pages, [1])
        subscription.cancel()
    }

    // MARK: queryObserver.test.tsx

    func test_TQ_queryObserver_73_fetchStatusIdleWhileRestoring() {
        let env = TestEnv()
        env.client.isRestoring = true
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }))
        XCTAssertEqual(observer.result.fetchStatus, .idle)
    }
}

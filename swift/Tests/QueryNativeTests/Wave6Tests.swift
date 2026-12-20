import XCTest
@testable import QueryNative

/// SPEC §16 (Wave 6): streamed queries.
@MainActor
final class Wave6Tests: XCTestCase {
    private func listOptions(
        _ source: StreamTestSource<Int>, mode: StreamRefetchMode = .reset, cancelOnUnsubscribe: Bool? = nil
    ) -> QueryOptions<[Int]> {
        QueryOptions(
            queryKey: ["stream"],
            queryFn: streamedQuery(streamFn: { _ in source.make() }, refetchMode: mode),
            cancelOnUnsubscribe: cancelOnUnsubscribe
        )
    }

    func test_W6_01_dataWrittenPerChunkAndStreamErrorIsQueryError() async {
        let env = TestEnv()
        let source = StreamTestSource<Int>()
        let observer = QueryObserver(client: env.client, options: listOptions(source))
        let subscription = observer.subscribe()
        await waitUntil { source.calls == 1 }
        source.latest?.yield(1)
        await waitUntil { observer.result.data == [1] }
        assertStreamResult(observer.result, .success, .fetching, [1])
        source.latest?.yield(2)
        await waitUntil { observer.result.data == [1, 2] }
        assertStreamResult(observer.result, .success, .fetching, [1, 2])

        source.latest?.finish(throwing: TestError("stream"))
        await waitUntil { observer.result.isError }
        assertStreamResult(observer.result, .error, .idle, [1, 2])
        XCTAssertEqual(observer.result.error as? TestError, TestError("stream"))
        subscription.cancel()
    }

    func test_W6_01_fetchQueryReturnsTheCollectedData() async throws {
        let env = TestEnv()
        let source = StreamTestSource<Int>()
        let fetch = Task { try await env.client.fetchQuery(listOptions(source)) }
        await waitUntil { source.calls == 1 }
        source.latest?.yield(1)
        source.latest?.yield(2)
        source.latest?.finish()
        let data = try await fetch.value
        XCTAssertEqual(data, [1, 2])
        XCTAssertEqual(env.client.getQueryData(["stream"], as: [Int].self), [1, 2])
    }

    func test_W6_02_reducerFoldsChunksFromInitialValue() async {
        let env = TestEnv()
        let source = StreamTestSource<Int>()
        let observer = QueryObserver(client: env.client, options: QueryOptions<Int>(
            queryKey: ["sum"],
            queryFn: streamedQuery(streamFn: { _ in source.make() }, reducer: { $0 + $1 }, initialValue: 100)
        ))
        let subscription = observer.subscribe()
        await waitUntil { source.calls == 1 }
        source.latest?.yield(1)
        await waitUntil { observer.result.data == 101 }
        source.latest?.yield(2)
        await waitUntil { observer.result.data == 103 }
        source.latest?.finish()
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, 103)
        subscription.cancel()
    }

    func test_W6_02_throwingReducerFailsTheFetch() async {
        let env = TestEnv()
        let source = StreamTestSource<Int>()
        let observer = QueryObserver(client: env.client, options: QueryOptions<[Int]>(
            queryKey: ["k"],
            queryFn: streamedQuery(streamFn: { _ in source.make() }, reducer: { accumulated, chunk in
                if chunk < 0 { throw TestError("bad chunk") }
                return accumulated + [chunk]
            }, initialValue: [])
        ))
        let subscription = observer.subscribe()
        await waitUntil { source.calls == 1 }
        source.latest?.yield(1)
        source.latest?.yield(-1)
        await waitUntil { observer.result.isError }
        assertStreamResult(observer.result, .error, .idle, [1])
        XCTAssertEqual(observer.result.error as? TestError, TestError("bad chunk"))
        subscription.cancel()
    }

    func test_W6_03_replaceKeepsOldDataWhenTheNewStreamFails() async {
        let env = TestEnv()
        let source = StreamTestSource<Int>()
        let observer = QueryObserver(client: env.client, options: listOptions(source, mode: .replace))
        let subscription = observer.subscribe()
        await waitUntil { source.calls == 1 }
        source.latest?.yield(1)
        source.latest?.finish()
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [1])

        let refetch = Task { await observer.refetch() }
        await waitUntil { source.calls == 2 }
        source.latest?.yield(7)
        await settle()
        assertStreamResult(observer.result, .success, .fetching, [1])
        source.latest?.finish(throwing: TestError("stream"))
        _ = await refetch.value
        assertStreamResult(observer.result, .error, .idle, [1])
        subscription.cancel()
    }

    func test_W6_03_appendBuildsOnSetQueryData() async {
        let env = TestEnv()
        env.client.setQueryData(["stream"], [5])
        let source = StreamTestSource<Int>()
        let observer = QueryObserver(client: env.client, options: listOptions(source, mode: .append))
        let subscription = observer.subscribe()
        await waitUntil { source.calls == 1 }
        assertStreamResult(observer.result, .success, .fetching, [5])
        source.latest?.yield(6)
        source.latest?.finish()
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [5, 6])
        subscription.cancel()
    }

    func test_W6_04_cancelStopsCollectingAndKeepsCollectedData() async {
        let env = TestEnv()
        let source = StreamTestSource<Int>()
        let observer = QueryObserver(client: env.client, options: listOptions(source))
        let subscription = observer.subscribe()
        await waitUntil { source.calls == 1 }
        source.latest?.yield(1)
        source.latest?.yield(2)
        await waitUntil { observer.result.data == [1, 2] }

        await env.client.cancelQueries(["stream"])
        assertStreamResult(observer.result, .success, .idle, [1, 2])
        await waitUntil { source.terminations.value == 1 }
        source.latest?.yield(3)
        await settle()
        assertStreamResult(observer.result, .success, .idle, [1, 2])
        subscription.cancel()
    }

    func test_W6_04_cancelOnUnsubscribeStopsTheStream() async {
        let env = TestEnv()
        let source = StreamTestSource<Int>()
        let observer = QueryObserver(client: env.client, options: listOptions(source, cancelOnUnsubscribe: true))
        let subscription = observer.subscribe()
        await waitUntil { source.calls == 1 }
        source.latest?.yield(1)
        await waitUntil { observer.result.data == [1] }

        subscription.cancel()
        await waitUntil { source.terminations.value == 1 }
        let state = env.client.getQueryState(["stream"], as: [Int].self)
        assertStreamState(state, .success, .idle, [1])
    }

    func test_W6_04_streamKeepsRunningAfterUnsubscribeByDefault() async {
        let env = TestEnv()
        let source = StreamTestSource<Int>()
        let observer = QueryObserver(client: env.client, options: listOptions(source))
        let subscription = observer.subscribe()
        await waitUntil { source.calls == 1 }
        source.latest?.yield(1)
        await waitUntil { observer.result.data == [1] }

        subscription.cancel()
        source.latest?.yield(2)
        await waitUntil { env.client.getQueryData(["stream"], as: [Int].self) == [1, 2] }
        XCTAssertEqual(source.terminations.value, 0)
        source.latest?.finish()
        await waitUntil { env.client.getQueryState(["stream"], as: [Int].self)?.fetchStatus == .idle }
        assertStreamState(env.client.getQueryState(["stream"], as: [Int].self), .success, .idle, [1, 2])
    }

    func test_W6_04_refetchWithoutCancelJoinsTheRunningStream() async {
        let env = TestEnv()
        let source = StreamTestSource<Int>()
        let observer = QueryObserver(client: env.client, options: listOptions(source))
        let subscription = observer.subscribe()
        await waitUntil { source.calls == 1 }
        let joined = Task { await observer.refetch(cancelRefetch: false) }
        await settle()
        source.latest?.yield(1)
        source.latest?.finish()
        let result = await joined.value
        XCTAssertEqual(source.calls, 1)
        XCTAssertEqual(result.data, [1])
        subscription.cancel()
    }

    /// The stream finds its cache entry by the query's own hash: a query whose options set `queryKeyHashFn`
    /// (not the client defaults) still gets every chunk written while it fetches.
    func test_W6_01_streamWritesPerChunkWithQueryOwnKeyHashFn() async {
        let env = TestEnv()
        let source = StreamTestSource<Int>()
        var options = QueryOptions<[Int]>(
            queryKey: ["stream", 1], queryFn: streamedQuery(streamFn: { _ in source.make() })
        )
        options.queryKeyHashFn = { _ in "custom-stream-hash" }
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        XCTAssertNotNil(env.client.queryCache.find(queryHash: "custom-stream-hash"))
        await waitUntil { source.calls == 1 }
        source.latest?.yield(1)
        await waitUntil { observer.result.data == [1] }
        assertStreamResult(observer.result, .success, .fetching, [1])
        source.latest?.yield(2)
        await waitUntil { observer.result.data == [1, 2] }
        assertStreamResult(observer.result, .success, .fetching, [1, 2])
        source.latest?.finish()
        await waitUntil { observer.result.fetchStatus == .idle }
        assertStreamResult(observer.result, .success, .idle, [1, 2])
        subscription.cancel()
    }

    /// The query function context carries the hash of the query being fetched.
    func test_W6_01_contextCarriesQueryOwnHash() async throws {
        let env = TestEnv()
        let seen = Box<String?>(nil)
        var options = QueryOptions<String>(queryKey: ["k"], queryFn: { context in
            seen.value = context.queryHash
            return "data"
        })
        options.queryKeyHashFn = { _ in "own-hash" }
        _ = try await env.client.fetchQuery(options)
        XCTAssertEqual(seen.value, "own-hash")
    }
}

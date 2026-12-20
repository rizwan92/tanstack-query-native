import Foundation
import XCTest
@testable import QueryNative

/// One test (or more) per SPEC §15 item (W5-01 … W5-06). W5-07 is N/A on native.
@MainActor
final class Wave5Tests: XCTestCase {
    func test_W5_01_dehydrateDefaultsAndOptions() async throws {
        let env = TestEnv()
        env.client.setQueryData(["ok"], "data")
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["bad"], queryFn: { _ in throw TestError() }))
        _ = try await env.client.fetchInfiniteQuery(InfiniteQueryOptions<Int, Int>(
            queryKey: ["feed"], initialPageParam: 0, getNextPageParam: { _, _, _, _ in nil }, meta: ["m": 1],
            queryFn: { $0.pageParam }
        ))
        env.online.setOnline(false)
        let paused = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationKey: ["add"], mutationFn: { v, _ in v }, scope: "s", meta: ["x": "y"]
        ))
        paused.mutate("v")
        env.online.setOnline(true)
        env.online.setOnline(false)
        _ = env.client.mutationCache.build(MutationOptions<String, String, Void>(mutationKey: ["idle"]))

        let state = dehydrate(env.client)
        XCTAssertEqual(state.queries.map(\.queryKey), [["ok"], ["feed"]], "only success queries")
        let feed = try XCTUnwrap(state.queries.last)
        XCTAssertEqual(feed.queryType, .infinite)
        XCTAssertEqual(feed.queryHash, QueryKey(["feed"]).hash)
        XCTAssertEqual(feed.meta?["m"] as? Int, 1)
        XCTAssertEqual(feed.state.data as? InfiniteData<Int, Int>, InfiniteData(pages: [0], pageParams: [0]))
        XCTAssertEqual(state.mutations.count, 1, "only paused mutations")
        let mutation = try XCTUnwrap(state.mutations.first)
        XCTAssertEqual(mutation.mutationKey, ["add"])
        XCTAssertEqual(mutation.scope, "s")
        XCTAssertEqual(mutation.meta?["x"] as? String, "y")
        XCTAssertEqual(mutation.state.variables as? String, "v")
        XCTAssertTrue(mutation.state.isPaused)

        let custom = dehydrate(env.client, options: DehydrateOptions(
            shouldDehydrateQuery: { $0.status == .error },
            shouldDehydrateMutation: { $0.status == .idle },
            serializeData: { "s:\($0)" }
        ))
        XCTAssertEqual(custom.queries.map(\.queryKey), [["bad"]])
        XCTAssertEqual(custom.mutations.map(\.mutationKey), [["idle"]])
        let serialized = dehydrate(env.client, options: DehydrateOptions(serializeData: { "s:\($0)" }))
        XCTAssertEqual(serialized.queries.first?.state.data as? String, "s:data")
    }

    func test_W5_02_hydrateRules() async throws {
        let source = TestEnv()
        source.client.setQueryData(["new"], "hydrated")
        source.client.setQueryData(["old"], "hydrated")
        source.client.setQueryData(["absent"], 42)
        let state = dehydrate(source.client)

        let target = TestEnv()
        await target.advance(10)
        target.client.setQueryData(["old"], "local, newer")
        _ = target.client.queryCache.build(target.client.resolve(QueryOptions<String>(queryKey: ["new"])))
        hydrate(target.client, state, options: HydrateOptions(queries: QueryDefaults(staleTime: .infinite)))
        XCTAssertEqual(target.client.getQueryData(["new"], as: String.self), "hydrated", "newer hydrated data wins")
        XCTAssertEqual(target.client.getQueryData(["old"], as: String.self), "local, newer", "newer local data wins")
        let absent = try XCTUnwrap(target.client.getQueryState(["absent"], as: Int.self))
        XCTAssertEqual(absent.data, 42)
        XCTAssertEqual(absent.status, .success)
        XCTAssertEqual(absent.fetchStatus, .idle)

        // A hydrated query is typed by its data; an observer of that type uses it without fetching (fresh by the
        // hydrate defaults' staleTime).
        let calls = Counter()
        let observer = QueryObserver(client: target.client, options: countingOptions(["absent"], counter: calls, staleTime: .infinite) { _ in 0 })
        let subscription = observer.subscribe()
        await settle()
        XCTAssertEqual(observer.result.data, 42)
        XCTAssertEqual(calls.value, 0)
        subscription.cancel()

        // deserializeData from the call.
        hydrate(target.client, DehydratedState(queries: [DehydratedQuery(queryKey: ["n"], state: {
            var s = AnyQueryState()
            s.data = "7"
            s.dataUpdatedAt = 1
            s.status = .success
            return s
        }())]), options: HydrateOptions(deserializeData: { Int($0 as! String)! }))
        XCTAssertEqual(target.client.getQueryData(["n"], as: Int.self), 7)
    }

    func test_W5_02_queryWithoutDataIsRetypedOnFirstBuild() async throws {
        let target = TestEnv()
        var errored = AnyQueryState()
        errored.status = .error
        errored.error = PersistedError(message: "boom")
        errored.errorUpdatedAt = 5
        hydrate(target.client, DehydratedState(queries: [DehydratedQuery(queryKey: ["e"], state: errored)]),
                options: HydrateOptions(queries: QueryDefaults(retry: 7)))
        XCTAssertNotNil(target.client.queryCache.find(["e"]) as? CachedQuery<any Sendable>)
        let observer = QueryObserver(client: target.client, options: QueryOptions<String>(
            queryKey: ["e"], queryFn: { _ in "fixed" }
        ))
        XCTAssertEqual(observer.result.status, .error, "the hydrated error state is kept")
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data == "fixed" }
        XCTAssertNotNil(target.client.queryCache.query(["e"], as: String.self))
        subscription.cancel()
    }

    func test_W5_02_infiniteQueryStaysInfiniteAndRefetchesAllPages() async throws {
        let source = TestEnv()
        let options = InfiniteQueryOptions<Int, Int>(
            queryKey: ["feed"], initialPageParam: 0, getNextPageParam: { _, _, param, _ in param < 2 ? param + 1 : nil },
            queryFn: { $0.pageParam * 10 }
        )
        _ = try await source.client.fetchInfiniteQuery(options, pages: 3)
        var codec = JSONDehydratedStateCodec()
        codec.register(["feed"], as: InfiniteData<Int, Int>.self)
        let target = TestEnv()
        hydrate(target.client, try roundTrip(dehydrate(source.client), codec))
        XCTAssertEqual(target.client.queryCache.find(["feed"])?.queryType, .infinite)
        let observer = InfiniteQueryObserver(client: target.client, options: InfiniteQueryOptions<Int, Int>(
            queryKey: ["feed"], initialPageParam: 0, getNextPageParam: { _, _, param, _ in param < 5 ? param + 1 : nil },
            queryFn: { $0.pageParam * 10 + 1 }
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data?.pages == [1, 11, 21] }
        XCTAssertEqual(observer.result.data?.pageParams, [0, 1, 2], "the refetch reloaded all three pages")
        subscription.cancel()
    }

    func test_W5_03_hydratedPausedMutationRunsWithDefaultsFunction() async throws {
        let source = TestEnv()
        source.online.setOnline(false)
        let observer = MutationObserver(client: source.client, options: MutationOptions<Int, Int, Void>(
            mutationKey: ["add"], mutationFn: { v, _ in v }
        ))
        observer.mutate(41)
        var codec = JSONDehydratedStateCodec()
        codec.registerMutation(["add"], variables: Int.self, data: Int.self)
        let state = try roundTrip(dehydrate(source.client), codec)

        let target = TestEnv()
        let calls = Counter()
        target.client.setMutationDefaults(["add"], MutationDefaults(mutationFn: { v, _ in
            calls.increment()
            return (v as! Int) + 1
        }))
        hydrate(target.client, state)
        let mutation = try XCTUnwrap(target.client.mutationCache.getAll().first)
        XCTAssertTrue(mutation.isPaused)
        XCTAssertEqual(target.client.isMutating(), 1)
        await settle()
        XCTAssertEqual(calls.value, 0, "nothing runs it until it is resumed")
        await target.client.resumePausedMutations()
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual(mutation.status, .success)
        XCTAssertEqual(mutation.anyState.data as? Int, 42)

        // Without a function from the defaults the restored mutation fails with `missingMutationFunction`.
        let bare = TestEnv()
        hydrate(bare.client, state)
        await bare.client.resumePausedMutations()
        XCTAssertEqual(bare.client.mutationCache.getAll().first?.status, .error)
    }

    func test_W5_04_persisterWrapsQueryFunction() async throws {
        let env = TestEnv()
        let stored = Box<[String: String]>([:])
        let calls = Counter()
        let persister: QueryPersister<String> = { queryFn, context in
            if let value = stored.value[context.queryKey.hash] { return value }
            let value = try await queryFn(context)
            stored.update { $0[context.queryKey.hash] = value }
            return value
        }
        let options = QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "v\(calls.increment())" }, persister: persister)
        let value1 = try await env.client.fetchQuery(options)
        XCTAssertEqual(value1, "v1")
        env.client.removeQueries(["k"])
        let value2 = try await env.client.fetchQuery(options)
        XCTAssertEqual(value2, "v1", "answered from storage")
        XCTAssertEqual(calls.value, 1)

        // offlineFirst by default: the first attempt runs even offline.
        env.online.setOnline(false)
        let offline = try await env.client.fetchQuery(QueryOptions<String>(
            queryKey: ["offline"], queryFn: { _ in "net" }, persister: { _, _ in "disk" }
        ))
        XCTAssertEqual(offline, "disk")
        XCTAssertEqual(env.client.resolve(options).networkMode, .offlineFirst)

        // From defaults, typed per query.
        env.online.setOnline(true)
        env.client.setQueryDefaults(["d"], QueryDefaults(persister: { queryFn, context in
            "wrapped \(try await queryFn(context))"
        }))
        let value3 = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["d", 1], queryFn: { _ in "x" }))
        XCTAssertEqual(value3, "wrapped x")
    }

    func test_W5_05_isRestoringHoldsFetchesUntilRestored() async {
        let env = TestEnv()
        let calls = Counter()
        env.client.isRestoring = true
        let fresh = QueryObserver(client: env.client, options: countingOptions(["fresh"], counter: calls, staleTime: .infinite) { _ in "net" })
        let stale = QueryObserver(client: env.client, options: countingOptions(["stale"], counter: calls) { _ in "net" })
        let s1 = fresh.subscribe()
        let s2 = stale.subscribe()
        await settle()
        XCTAssertEqual(calls.value, 0, "no fetch while restoring")
        XCTAssertEqual(fresh.result.fetchStatus, .idle)
        env.client.focusManager.setFocused(false)
        env.client.focusManager.setFocused(true)
        await settle()
        XCTAssertEqual(calls.value, 0, "no focus refetch while restoring")

        var restored = AnyQueryState()
        restored.data = "disk"
        restored.dataUpdatedAt = env.clock.now()
        restored.status = .success
        hydrate(env.client, DehydratedState(queries: [
            DehydratedQuery(queryKey: ["fresh"], state: restored), DehydratedQuery(queryKey: ["stale"], state: restored),
        ]))
        XCTAssertEqual(fresh.result.data, "disk")
        env.client.isRestoring = false
        await waitUntil { stale.result.data == "net" }
        XCTAssertEqual(fresh.result.data, "disk", "fresh restored data is not refetched")
        XCTAssertEqual(calls.value, 1, "the stale one fetched once restoring ended")
        s1.cancel()
        s2.cancel()
    }

    // MARK: W5-06

    private func codec() -> JSONDehydratedStateCodec {
        var codec = JSONDehydratedStateCodec()
        codec.register(["todos"], as: [String].self)
        codec.registerMutation(["add"], variables: String.self, data: String.self)
        return codec
    }

    func test_W5_06_persistQueryClientRestoresThenSavesThrottled() async throws {
        let persister = InMemoryPersister(codec: codec())
        let first = TestEnv()
        let saving = persistQueryClient(first.client, persister: persister, buster: "v1")
        XCTAssertTrue(first.client.isRestoring)
        let value4 = await saving.restored()
        XCTAssertFalse(value4, "nothing stored yet")
        XCTAssertFalse(first.client.isRestoring)

        first.client.setQueryData(["todos"], ["a"])
        first.client.setQueryData(["todos"], ["a", "b"])
        await settle()
        XCTAssertTrue(saving.hasPendingSave)
        XCTAssertEqual(persister.persistCount, 0, "throttled")
        await first.advance(1000)
        await waitUntil { persister.persistCount == 1 }
        XCTAssertTrue(persister.storedText?.contains("todos") ?? false)
        first.client.setQueryData(["other"], 1)
        await first.advance(1000)
        await waitUntil { persister.persistCount == 2 }
        saving.cancel()
        first.client.setQueryData(["todos"], ["c"])
        await first.advance(1000)
        XCTAssertEqual(persister.persistCount, 2, "cancelled: no more saves")

        let second = TestEnv()
        let calls = Counter()
        let restoring = persistQueryClient(second.client, persister: persister, buster: "v1")
        let observer = QueryObserver(client: second.client, options: countingOptions(["todos"], counter: calls, staleTime: .infinite) { _ in ["net"] })
        let subscription = observer.subscribe()
        XCTAssertEqual(observer.result.fetchStatus, .idle, "restoring: no fetch")
        let value5 = await restoring.restored()
        XCTAssertTrue(value5)
        XCTAssertEqual(observer.result.data, ["a", "b"])
        XCTAssertNil(second.client.queryCache.find(["other"]), "no registered type: not stored")
        await settle()
        XCTAssertEqual(calls.value, 0)
        subscription.cancel()
        restoring.cancel()
    }

    func test_W5_06_maxAgeAndBusterDiscardSnapshot() async throws {
        let persister = InMemoryPersister()
        let env = TestEnv()
        env.client.setQueryData(["todos"], ["a"])
        try await persistQueryClientSave(env.client, persister: persister, buster: "v1")

        let busted = TestEnv()
        let value6 = await persistQueryClient(busted.client, persister: persister, buster: "v2").restored()
        XCTAssertFalse(value6)
        XCTAssertNil(busted.client.getQueryData(["todos"], as: [String].self))
        let afterBuster = try await persister.restore()
        XCTAssertNil(afterBuster, "a busted snapshot is removed")

        try await persistQueryClientSave(env.client, persister: persister, buster: "v1")
        let old = TestEnv()
        await old.advance(QueryDuration.minutes(24 * 60).milliseconds! + 1)
        let value7 = await persistQueryClientRestore(old.client, persister: persister, buster: "v1")
        XCTAssertFalse(value7)
        let afterMaxAge = try await persister.restore()
        XCTAssertNil(afterMaxAge, "an expired snapshot is removed")

        try await persistQueryClientSave(env.client, persister: persister, buster: "v1")
        let ok = TestEnv()
        await ok.advance(1000)
        let value8 = await persistQueryClientRestore(ok.client, persister: persister, maxAge: .seconds(2), buster: "v1")
        XCTAssertTrue(value8)
        XCTAssertEqual(ok.client.getQueryData(["todos"], as: [String].self), ["a"])
    }

    func test_W5_06_filePersisterRoundTrip() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tqn-w5-\(UUID().uuidString)")
            .appendingPathComponent("cache.json")
        let persister = FilePersister(url: url, codec: codec())
        let source = TestEnv()
        source.client.setQueryData(["todos"], ["x", "y"])
        source.online.setOnline(false)
        MutationObserver(client: source.client, options: MutationOptions<String, String, Void>(
            mutationKey: ["add"], mutationFn: { v, _ in v }
        )).mutate("z")
        try await persistQueryClientSave(source.client, persister: persister, buster: "b")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        let target = TestEnv()
        target.client.setMutationDefaults(["add"], MutationDefaults(mutationFn: { v, _ in "saved \(v)" }))
        let value9 = await persistQueryClientRestore(target.client, persister: persister, buster: "b")
        XCTAssertTrue(value9)
        XCTAssertEqual(target.client.getQueryData(["todos"], as: [String].self), ["x", "y"])
        await target.client.resumePausedMutations()
        XCTAssertEqual(target.client.mutationCache.getAll().first?.anyState.data as? String, "saved z")

        try await persister.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        let gone = try await persister.restore()
        XCTAssertNil(gone)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    func test_W5_06_codecSkipsUnregisteredAndKeepsErrorsAsText() throws {
        var state = DehydratedState()
        var s = AnyQueryState()
        s.status = .error
        s.error = TestError("bad")
        s.errorUpdateCount = 1
        state.queries = [
            DehydratedQuery(queryKey: ["todos"], state: s, meta: ["n": 1, "skip": Date()]),
            DehydratedQuery(queryKey: ["unknown"], state: s),
        ]
        let decoded = try roundTrip(state, codec())
        XCTAssertEqual(decoded.queries.map(\.queryKey), [["todos"]])
        let query = try XCTUnwrap(decoded.queries.first)
        XCTAssertEqual(query.state.status, .error)
        XCTAssertEqual((query.state.error as? PersistedError)?.message, String(describing: TestError("bad")))
        XCTAssertEqual(query.meta?["n"] as? Int, 1)
        XCTAssertNil(query.meta?["skip"], "non-JSON meta values are dropped")
    }
}

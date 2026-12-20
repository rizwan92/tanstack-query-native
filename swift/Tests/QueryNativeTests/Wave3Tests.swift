import XCTest
@testable import QueryNative

/// One test per SPEC §13 item (W3-01 … W3-14).
@MainActor
final class Wave3Tests: XCTestCase {
    func test_W3_01_publicQueryCache() async throws {
        let env = TestEnv()
        let cache = env.client.queryCache
        let built = cache.build(QueryOptions<String>(queryKey: ["todos", 1], queryFn: { _ in "one" }))
        XCTAssertTrue(cache.build(QueryOptions<String>(queryKey: ["todos", 1])) === built, "build gets the existing query")
        env.client.setQueryData(["todos", 2], "two")
        env.client.setQueryData(["users"], "u")

        XCTAssertTrue(cache.find(QueryFilters(queryKey: ["todos", 1])) === built)
        XCTAssertNil(cache.find(QueryFilters(queryKey: ["todos"])), "find matches exactly by default")
        XCTAssertTrue(cache.find(QueryFilters(queryKey: ["todos"], exact: false)) === built, "first prefix match")
        XCTAssertEqual(cache.findAll(QueryFilters(queryKey: ["todos"])).map(\.queryKey), [["todos", 1], ["todos", 2]])
        XCTAssertEqual(cache.getAll().map(\.queryKey), [["todos", 1], ["todos", 2], ["users"]], "oldest first")

        cache.remove(built)
        XCTAssertNil(cache.find(["todos", 1]))
        cache.clear()
        XCTAssertTrue(cache.getAll().isEmpty)
    }

    func test_W3_02_queryCacheEvents() async {
        let env = TestEnv()
        let (events, subscription) = recordQueryEvents(env.client.queryCache)
        let observer = QueryObserver(client: env.client, options: sleepingOptions(["k"], env.clock, "data"))
        let observed = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        await waitUntil { observer.result.isSuccess }
        observer.setOptions(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "data" }, staleTime: .infinite))
        observed.cancel()
        env.client.removeQueries(["k"])
        XCTAssertEqual(events.values.map(\.kind), [
            .added, .observerResultsUpdated, .observerAdded, .updated(.fetch), .observerResultsUpdated,
            .updated(.success), .observerOptionsUpdated, .observerResultsUpdated, .observerRemoved, .removed,
        ])
        let query = observer.query
        XCTAssertTrue(events.values.allSatisfy { $0.query === query }, "each event carries the query")
        XCTAssertTrue(events.values[2].observer === observer)
        subscription.cancel()
    }

    func test_W3_03_queryCacheCallbacks() async {
        let calls = Recorder<String>()
        let observerData = Box<String?>(nil)
        let env = TestEnv(queryCacheConfig: QueryCacheConfig(
            onSuccess: { data, query in calls.append("success \(data) \(query.queryKey)") },
            onError: { error, _ in calls.append("error \((error as? TestError)?.message ?? "")") },
            onSettled: { data, error, _ in
                calls.append("settled \(data.map { "\($0)" } ?? "nil") \(error == nil ? "nil" : "error")")
            }
        ))
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["ok"], queryFn: { _ in "data" }))
        let subscription = observer.subscribe { result in
            if result.isSuccess, observerData.value == nil { observerData.value = "\(calls.count)" }
        }
        await waitUntil { observer.result.isSuccess }
        XCTAssertEqual(calls.values, ["success data [\"ok\"]", "settled data nil"])
        XCTAssertEqual(observerData.value, "2", "callbacks ran before the observer heard of the success")
        subscription.cancel()

        calls.values = []
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["bad"], queryFn: { _ in throw TestError("x") }))
        XCTAssertEqual(calls.values, ["error x", "settled nil error"], "once per outcome")
    }

    func test_W3_04_publicMutationCacheAndEvents() async throws {
        let env = TestEnv()
        let cache = env.client.mutationCache
        let (events, subscription) = recordMutationEvents(cache)
        let first = cache.build(MutationOptions<Int, Int, Void>(mutationKey: ["a", 1], mutationFn: { v, _ in v }))
        let second = cache.build(MutationOptions<Int, Int, Void>(mutationKey: ["a", 2], mutationFn: { v, _ in v }))
        XCTAssertTrue(cache.find(MutationFilters(mutationKey: ["a", 1])) === first)
        XCTAssertNil(cache.find(MutationFilters(mutationKey: ["a"])), "find matches exactly by default")
        XCTAssertEqual(cache.findAll(MutationFilters(mutationKey: ["a"])).count, 2)
        XCTAssertTrue(cache.getAll().first === first)

        let result = try await second.execute(7)
        XCTAssertEqual(result, 7)
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(mutationFn: { v, _ in v }))
        first.addObserver(observer)
        first.addObserver(observer)
        first.removeObserver(observer)
        cache.remove(first)
        cache.clear()
        XCTAssertTrue(cache.getAll().isEmpty)
        XCTAssertEqual(events.values.map(\.kind), [
            .added, .added, .updated(.pending), .updated(.success), .observerAdded, .observerRemoved, .removed, .removed,
        ])
        subscription.cancel()
    }

    func test_W3_05_mutationCacheCallbacksRunBeforeOptionHooks() async throws {
        let order = Recorder<String>()
        let env = TestEnv(mutationCacheConfig: MutationCacheConfig(
            onMutate: { variables, mutation, context in
                order.append("cache onMutate \(variables) \(mutation.mutationKey ?? []) \(context.mutationKey ?? [])")
            },
            onSuccess: { data, _, onMutateResult, _, _ in order.append("cache onSuccess \(data) \(onMutateResult ?? "nil")") },
            onError: { _, _, _, _, _ in order.append("cache onError") },
            onSettled: { _, _, _, _, _, _ in order.append("cache onSettled") }
        ))
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, String>(
            mutationKey: ["m"],
            mutationFn: { v, _ in v * 2 },
            onMutate: { _, _ in order.append("onMutate"); return "ctx" },
            onSuccess: { _, _, _, _ in order.append("onSuccess") },
            onError: { _, _, _, _ in order.append("onError") },
            onSettled: { _, _, _, _, _ in order.append("onSettled") }
        ))
        _ = try await observer.mutateAsync(2)
        XCTAssertEqual(order.values, [
            "cache onMutate 2 [\"m\"] [\"m\"]", "onMutate", "cache onSuccess 4 ctx", "onSuccess", "cache onSettled", "onSettled",
        ])
    }

    func test_W3_06_mutationGcTimeAndMutationState() async {
        let env = TestEnv()
        let latch = Latch()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationKey: ["save"], mutationFn: { v, _ in try await latch.wait(); return v.uppercased() }, gcTime: 10
        ))
        let subscription = observer.subscribe { _ in }
        observer.mutate("a")
        XCTAssertEqual(env.client.isMutating(), 1)
        XCTAssertEqual(env.client.mutationState(MutationFilters(mutationKey: ["save"])) { $0.status }, [.pending])
        var stream = env.client.watchMutationState(MutationFilters(mutationKey: ["save"])) { $0.status }.makeAsyncIterator()
        let firstValue = await stream.next()
        XCTAssertEqual(firstValue, [.pending])
        latch.open()
        await waitUntil { observer.isSuccess }
        let next = await stream.next()
        XCTAssertEqual(next, [.success])
        XCTAssertEqual(env.client.isMutating(), 0, "isMutating counts pending mutations only")
        XCTAssertEqual(env.client.mutationState().first?.data as? String, "A")

        await env.advance(20)
        XCTAssertEqual(env.client.mutationCache.getAll().count, 1, "kept while the observer is subscribed")
        subscription.cancel()
        await env.advance(9)
        XCTAssertEqual(env.client.mutationCache.getAll().count, 1)
        await env.advance(1)
        XCTAssertTrue(env.client.mutationCache.getAll().isEmpty, "collected gcTime after the last observer left")
    }

    func test_W3_07_getAndSetQueriesData() {
        let env = TestEnv()
        env.client.setQueryData(["n", 1], 1)
        env.client.setQueryData(["n", 2], 2)
        env.client.setQueryData(["s"], "text")
        XCTAssertEqual(env.client.getQueriesData(QueryFilters(queryKey: ["n"]), as: Int.self).map(\.data), [1, 2])
        let updated = env.client.setQueriesData(QueryFilters(queryKey: ["n"]), as: Int.self) { ($0 ?? 0) + 10 }
        XCTAssertEqual(updated.map(\.queryKey), [["n", 1], ["n", 2]])
        XCTAssertEqual(updated.map(\.data), [11, 12])
        XCTAssertEqual(env.client.getQueryData(["n", 2], as: Int.self), 12)
        XCTAssertTrue(env.client.setQueriesData(QueryFilters(queryKey: ["missing"]), 5).isEmpty)
        XCTAssertNil(env.client.queryCache.find(["missing"]), "never creates queries")
    }

    func test_W3_08_defaultsGetters() {
        let env = TestEnv(queries: QueryDefaults(retry: 0, networkMode: .always))
        env.client.setQueryDefaults(["todo"], QueryDefaults(gcTime: 100, meta: ["a": 1]))
        env.client.setQueryDefaults(["todo", "detail"], QueryDefaults(staleTime: 5000))
        env.client.setQueryDefaults(["other"], QueryDefaults(gcTime: 1))
        let merged = env.client.getQueryDefaults(["todo", "detail", 3])
        XCTAssertEqual(merged.gcTime, 100)
        XCTAssertEqual(merged.staleTime?.fixedValue, .milliseconds(5000))
        XCTAssertNil(merged.networkMode, "client-wide defaults are not included")

        let options = env.client.defaultQueryOptions(QueryOptions<String>(queryKey: ["todo", "detail"], gcTime: 7))
        XCTAssertEqual(options.gcTime, 7, "own options win")
        XCTAssertEqual(options.staleTime?.fixedValue, .milliseconds(5000))
        XCTAssertEqual(options.networkMode, .always)
        XCTAssertEqual(options.meta?["a"] as? Int, 1)
        XCTAssertNil(options.refetchOnMount, "unset everywhere stays nil")

        env.client.setMutationDefaults(["m"], MutationDefaults(retry: 1))
        env.client.setMutationDefaults(["m", "x"], MutationDefaults(gcTime: 3))
        let mutation = env.client.getMutationDefaults(["m", "x"])
        if case .count(1)? = mutation.retry {} else { XCTFail("retry from the shorter key") }
        XCTAssertEqual(mutation.gcTime, 3)
        XCTAssertNil(env.client.getMutationDefaults(["n"]).gcTime)
    }

    func test_W3_09_cancelWithoutRevertKeepsState() async {
        let env = TestEnv()
        env.client.setQueryData(["k"], "data")
        let query = env.client.queryCache.query(["k"], as: String.self)!
        let fetch = query.fetch(options: env.client.resolve(sleepingOptions(["k"], env.clock, delay: 100, "new")))
        await waitForSleepers(env.clock, 1)
        await env.client.cancelQueries(["k"], revert: false)
        let value = try? await fetch.value
        XCTAssertEqual(value, "data", "the caller gets the data the query keeps (D25)")
        let state = env.client.getQueryState(["k"], as: String.self)
        XCTAssertEqual(state?.fetchStatus, .idle)
        XCTAssertEqual(state?.status, .success)
        XCTAssertNil(state?.error, "no cancellation error in the state (D30)")
    }

    func test_W3_10_infiniteImperativeCallsAndRevalidateIfStale() async throws {
        let env = TestEnv()
        let calls = Counter()
        let options = InfiniteQueryOptions<String, Int>(
            queryKey: ["feed"], initialPageParam: 10,
            getNextPageParam: { _, _, last, _ in last >= 20 ? nil : last + 5 },
            queryFn: { context in calls.increment(); return "p\(context.pageParam)" }
        )
        let data = try await env.client.fetchInfiniteQuery(options, pages: 5)
        XCTAssertEqual(data.pages, ["p10", "p15", "p20"], "stops when getNextPageParam returns nil")
        XCTAssertEqual(calls.value, 3)

        await env.client.prefetchInfiniteQuery(
            InfiniteQueryOptions<String, Int>(
                queryKey: ["two"], initialPageParam: 0, getNextPageParam: { _, _, last, _ in last + 1 },
                queryFn: { "p\($0.pageParam)" }
            ),
            pages: 2
        )
        XCTAssertEqual(env.client.getQueryData(["two"], as: InfiniteData<String, Int>.self)?.pages, ["p0", "p1"])

        let cached = try await env.client.ensureInfiniteQueryData(options, revalidateIfStale: true)
        XCTAssertEqual(cached.pages, ["p10", "p15", "p20"], "cached pages come back at once")
        await waitUntil { calls.value == 6 }
        await waitUntil { env.client.getQueryState(["feed"], as: InfiniteData<String, Int>.self)?.fetchStatus == .idle }

        env.client.setQueryData(["plain"], "old")
        let plain = try await env.client.ensureQueryData(
            QueryOptions<String>(queryKey: ["plain"], queryFn: { _ in "new" }), revalidateIfStale: true
        )
        XCTAssertEqual(plain, "old")
        await waitUntil { env.client.getQueryData(["plain"], as: String.self) == "new" }
    }

    func test_W3_11_managerEventSourcesAndSubscribable() {
        let manager = OnlineManager()
        let log = Recorder<String>()
        let setter = Box<(@MainActor @Sendable (Bool) -> Void)?>(nil)
        manager.setEventListener { setOnline in
            log.append("setup")
            setter.value = setOnline
            return { log.append("cleanup") }
        }
        XCTAssertEqual(log.values, ["setup"], "the setup runs at once")
        setter.value?(false)
        XCTAssertFalse(manager.isOnline, "the setter writes the value")
        XCTAssertFalse(manager.hasListeners)
        let first = manager.subscribe { _ in }
        let second = manager.subscribe { _ in }
        XCTAssertTrue(manager.hasListeners)
        first.cancel()
        XCTAssertEqual(log.values, ["setup"])
        second.cancel()
        second.cancel()
        XCTAssertEqual(log.values, ["setup", "cleanup"], "cleanup when the last listener leaves, once")
        let third = manager.subscribe { _ in }
        XCTAssertEqual(log.values, ["setup", "cleanup", "setup"], "the kept setup runs again")
        manager.setEventListener { _ in log.append("setup2"); return nil }
        XCTAssertEqual(log.values, ["setup", "cleanup", "setup", "cleanup", "setup2"], "replacing runs the old cleanup")
        third.cancel()

        let focus = FocusManager()
        focus.setEventListener { setFocused in setFocused(false); return nil }
        XCTAssertFalse(focus.isFocused)
    }

    func test_W3_12_notifyManagerBatching() {
        let manager = NotifyManager()
        let calls = Recorder<String>()
        manager.batch {
            manager.schedule { calls.append("a") }
            manager.batch { manager.schedule { calls.append("b") } }
            XCTAssertEqual(calls.values, [], "nothing is delivered inside the batch")
        }
        XCTAssertEqual(calls.values, ["a", "b"])

        struct Boom: Error {}
        XCTAssertThrowsError(try manager.batch {
            manager.schedule { calls.append("c") }
            throw Boom()
        })
        XCTAssertEqual(calls.values, ["a", "b", "c"], "delivered also when the block throws")

        var queued: [@MainActor () -> Void] = []
        manager.setScheduler { queued.append($0) }
        let batched = manager.batchCalls { (value: Int) in calls.append("\(value)") }
        batched(1)
        XCTAssertEqual(queued.count, 1)
        queued.removeFirst()()
        XCTAssertEqual(calls.values.last, "1")
        manager.setScheduler(NotifyManager.defaultScheduler)

        // The client's observers deliver after the batch.
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<Int>(queryKey: ["n"], enabled: false))
        let results = Recorder<Int?>()
        let subscription = observer.subscribe { results.append($0.data) }
        env.client.notifyManager.batch {
            env.client.setQueryData(["n"], 1)
            env.client.setQueryData(["n"], 2)
            XCTAssertEqual(results.values, [])
        }
        XCTAssertEqual(results.values, [1, 2])
        subscription.cancel()
    }

    func test_W3_13_optimisticResults() async throws {
        let env = TestEnv()
        let options = sleepingOptions(["k"], env.clock, delay: 10, "fetched")
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["k"], enabled: false))
        let first = observer.getOptimisticResult(options)
        XCTAssertTrue(first.isLoading, "the first frame shows the fetch subscribing would start")
        XCTAssertFalse(observer.isSubscribed)
        XCTAssertEqual(env.client.queryCache.find(["k"])?.fetchStatus, .idle, "nothing was fetched")

        let fetch = Task { try await observer.fetchOptimistic(options) }
        await waitForSleepers(env.clock, 1)
        await env.advance(10)
        let result = try await fetch.value
        XCTAssertEqual(result.data, "fetched")
        XCTAssertTrue(result.isSuccess)

        env.client.setQueryData(["k"], "updated")
        XCTAssertEqual(observer.getOptimisticResult(options).data, "updated")
        XCTAssertEqual(observer.result.data, "updated", "the observer's result follows its own query")
    }

    func test_W3_14_notifyOnChangeProps() async {
        let env = TestEnv()
        env.client.setQueryData(["k"], "data")
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "data" }, staleTime: .infinite, notifyOnChangeProps: [.data]
        ))
        let results = Recorder<QueryResult<String>>()
        let subscription = observer.subscribe { results.append($0) }
        await observer.refetch()
        XCTAssertEqual(results.count, 0, "isFetching changed but data did not")
        XCTAssertFalse(observer.result.isFetching, "the observable result still follows every change")
        env.client.setQueryData(["k"], "new")
        XCTAssertEqual(results.values.map(\.data), ["new"])
        subscription.cancel()

        let all = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "new" }, staleTime: .infinite, notifyOnChangeProps: .function { .all }
        ))
        let allResults = Recorder<QueryResult<String>>()
        let allSubscription = all.subscribe { allResults.append($0) }
        await all.refetch()
        XCTAssertEqual(allResults.values.map(\.isFetching), [true, false])
        allSubscription.cancel()

        // watch streams are filtered too.
        var stream = env.client.watch(QueryOptions<String>(
            queryKey: ["k"], queryFn: { _ in "new" }, staleTime: .infinite, notifyOnChangeProps: [.data]
        )).makeAsyncIterator()
        let current = await stream.next()
        XCTAssertEqual(current?.data, "new")
        await env.client.invalidateQueries(["k"])
        env.client.setQueryData(["k"], "newer")
        let next = await stream.next()
        XCTAssertEqual(next?.data, "newer", "the refetch's fetching flag was skipped")
    }
}

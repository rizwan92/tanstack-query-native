import XCTest
@testable import QueryNative

/// An `Equatable` reference type, so tests can see which instance the cache keeps (W2-13).
final class Ref: Equatable, Sendable, CustomStringConvertible {
    let value: String
    init(_ value: String) { self.value = value }
    static func == (lhs: Ref, rhs: Ref) -> Bool { lhs.value == rhs.value }
    var description: String { "Ref(\(value))" }
}

/// One test per SPEC §12 item (W2-01 … W2-16).
@MainActor
final class Wave2Tests: XCTestCase {
    func test_W2_01_staleTimeStaticAndFunction() async throws {
        let env = TestEnv()
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["static"], queryFn: { _ in counter.increment(); return "data" }, staleTime: .static
        ))
        XCTAssertTrue(observer.result.isStale, "no data: stale even when static")
        let subscription = observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        XCTAssertFalse(observer.result.isStale)
        await env.client.invalidateQueries(["static"])
        XCTAssertFalse(observer.result.isStale, "static ignores invalidation")
        await env.client.refetchQueries()
        await env.client.invalidateQueries()
        XCTAssertEqual(counter.value, 1, "bulk refetches skip a static query with data")
        subscription.cancel()

        let options = QueryOptions<Int>(
            queryKey: ["fn"], queryFn: { _ in 20 },
            staleTime: .function { query in .milliseconds(Int64(query.state.data ?? 0)) }, gcTime: .infinite
        )
        _ = try await env.client.fetchQuery(options)
        let query = try XCTUnwrap(env.client.queryCache.query(["fn"], as: Int.self))
        let resolved = env.client.resolve(options)
        XCTAssertEqual(resolved.staleTime(query), .milliseconds(20), "the function reads the query")
        XCTAssertFalse(query.isStale(staleTime: resolved.staleTime(query)))
        await env.advance(20)
        XCTAssertTrue(query.isStale(staleTime: resolved.staleTime(query)))
        XCTAssertTrue(query.isStale(staleTime: .infinite) == false && query.isStale(staleTime: .static) == false)
    }

    func test_W2_02_functionOptions() async {
        let env = TestEnv()
        let counter = Counter()
        let enabled = Box(false)
        let options = QueryOptions<Int>(
            queryKey: ["e"], queryFn: { _ in counter.increment() },
            enabled: .function { _ in enabled.value },
            refetchInterval: .function { query in query.state.data == nil ? .zero : .milliseconds(10) }
        )
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        await settle()
        XCTAssertEqual(counter.value, 0, "enabled function returns false")
        XCTAssertFalse(observer.result.isEnabled)

        enabled.value = true
        await env.client.invalidateQueries(["e"])
        XCTAssertEqual(counter.value, 1, "the function is evaluated each time it is checked")
        XCTAssertTrue(observer.result.isEnabled)
        await env.advance(10)
        await waitUntil { counter.value == 2 }
        subscription.cancel()

        let calls = Counter()
        let initial = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["init"], enabled: false, refetchOnMount: .function { _ in .never },
            initialData: .function { calls.increment(); return "initial" },
            initialDataUpdatedAt: .function { 5 }
        ))
        _ = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["init"], enabled: false, initialData: .function { calls.increment(); return "other" }
        ))
        XCTAssertEqual(initial.result.data, "initial")
        XCTAssertEqual(initial.result.dataUpdatedAt, 5)
        XCTAssertEqual(calls.value, 1, "initialData runs once, when it is used")
    }

    func test_W2_03_skipToken() async throws {
        let env = TestEnv()
        env.client.setQueryData(["skip"], "cached")
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["skip"], queryFn: .skip))
        let subscription = observer.subscribe()
        XCTAssertFalse(observer.result.isEnabled)
        XCTAssertEqual(observer.result.data, "cached")
        await env.client.invalidateQueries(["skip"])
        await env.client.refetchQueries()
        XCTAssertEqual(env.client.getQueryState(["skip"], as: String.self)?.dataUpdateCount, 1, "never refetched")
        XCTAssertEqual(observer.result.fetchStatus, .idle)

        let cached = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["skip"], queryFn: .skip, staleTime: .static))
        XCTAssertEqual(cached, "cached", "static cached data is returned")
        do {
            _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["skip"], queryFn: .skip))
            XCTFail("stale data with skip must fail")
        } catch QueryError.missingQueryFunction(let key) {
            XCTAssertEqual(key, ["skip"])
        }
        let failed = env.client.getQueryState(["skip"], as: String.self)
        XCTAssertEqual(failed?.status, .error)
        XCTAssertEqual(failed?.data, "cached", "the query keeps its data")
        do {
            _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["none"], queryFn: .skip))
            XCTFail("expected missingQueryFunction")
        } catch QueryError.missingQueryFunction(let key) {
            XCTAssertEqual(key, ["none"])
        }
        await env.client.resetQueries(["skip"])
        XCTAssertEqual(observer.result.status, .pending)
        XCTAssertEqual(observer.result.fetchStatus, .idle, "reset does not fetch a skipped query")
        subscription.cancel()
    }

    func test_W2_04_selectErrorsAndMemoisation() async {
        let env = TestEnv()
        env.client.setQueryData(["sel"], 1)
        let calls = Counter()
        let options = QueryOptions<Int>(queryKey: ["sel"], enabled: false)
        let observer = QueryObserver(client: env.client, options: options) { (value: Int) -> String in
            calls.increment()
            if value == 2 { throw TestError("select") }
            return "\(value)"
        }
        let subscription = observer.subscribe()
        XCTAssertEqual(observer.result.data, "1")
        observer.setOptions(options)
        XCTAssertEqual(calls.value, 1, "same data and same select: not run again")
        env.client.setQueryData(["sel"], 2)
        XCTAssertEqual(observer.result.status, .error)
        XCTAssertEqual(observer.result.error as? TestError, TestError("select"))
        XCTAssertEqual(observer.result.data, "1", "the last good selected data is kept")
        observer.setOptions(options) { "v\($0)" }
        XCTAssertEqual(observer.result.status, .success, "recovers when select changes")
        XCTAssertEqual(observer.result.data, "v2")
        XCTAssertNil(observer.result.error)
        subscription.cancel()
    }

    func test_W2_05_throwOnError() async throws {
        let env = TestEnv()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["t"], queryFn: { _ in throw TestError("e") },
            throwOnError: .function { error, query in (error as? TestError)?.message == "e" && query.queryKey == ["t"] }
        ))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.isError && !observer.result.isFetching }
        XCTAssertTrue(observer.shouldThrowError, "the option decides for adapters")
        let quiet = await observer.refetch()
        XCTAssertTrue(quiet.isError, "plain refetch returns the error in the result")
        do {
            try await observer.refetch(throwOnError: true)
            XCTFail("expected a throw")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("e"))
        }
        do {
            try await env.client.refetchQueries(QueryFilters(queryKey: ["t"]), throwOnError: true)
            XCTFail("expected a throw")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("e"))
        }
        subscription.cancel()

        let off = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["t"], enabled: false))
        XCTAssertFalse(off.shouldThrowError, "default false")
    }

    func test_W2_06_metaAndContexts() async throws {
        let env = TestEnv()
        let client = env.client
        let clientID = ObjectIdentifier(client)
        let seen = Box<[String]>([])
        env.client.setQueryDefaults(["d"], QueryDefaults(meta: ["from": "defaults"]))
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["q"], queryFn: { context in
            seen.update { $0.append("\(context.meta?["source"] as? String ?? "-") \(ObjectIdentifier(context.client) == clientID)") }
            return "d"
        }, meta: ["source": "list"]))
        XCTAssertEqual(seen.value, ["list true"])
        XCTAssertEqual(env.client.queryCache.find(["q"])?.meta?["source"] as? String, "list")
        _ = try await env.client.fetchQuery(QueryOptions<String>(queryKey: ["d", 1], queryFn: { _ in "d" }))
        XCTAssertEqual(env.client.queryCache.find(["d", 1])?.meta?["from"] as? String, "defaults")

        let hooks = Recorder<String>()
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationKey: ["save"],
            mutationFn: { variables, context in
                seen.update { $0.append("fn \(context.meta?["a"] as? Int ?? 0) \(context.mutationKey!)") }
                return variables
            },
            onSuccess: { _, _, _, context in
                hooks.append("onSuccess \(context.mutationKey!) \(ObjectIdentifier(context.client) == clientID)")
            },
            onSettled: { _, _, _, _, context in hooks.append("onSettled \(context.meta?["a"] as? Int ?? 0)") },
            meta: ["a": 1]
        ))
        _ = try await observer.mutateAsync("x")
        XCTAssertEqual(seen.value.last, "fn 1 [\"save\"]")
        XCTAssertEqual(hooks.values, ["onSuccess [\"save\"] true", "onSettled 1"])
        XCTAssertEqual(env.client.mutationCache.mutations.first?.meta?["a"] as? Int, 1)
    }

    func test_W2_07_offlineFirstRunsFirstAttemptThenPausesRetries() async {
        let env = TestEnv()
        env.online.setOnline(false)
        let counter = Counter()
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(
            queryKey: ["o"], queryFn: { _ in
                if counter.increment() == 1 { throw TestError() }
                return "data"
            }, retry: 1, retryDelay: 10, networkMode: .offlineFirst
        ))
        XCTAssertEqual(observer.result.fetchStatus, .fetching, "offlineFirst starts while offline")
        let subscription = observer.subscribe()
        await waitForSleepers(env.clock, 1)
        XCTAssertEqual(counter.value, 1, "the first attempt ran offline")
        await env.advance(10)
        await waitUntil { observer.result.isPaused }
        XCTAssertEqual(counter.value, 1, "the retry waits for the network")
        env.online.setOnline(true)
        await waitUntil { observer.result.isSuccess }
        XCTAssertEqual(counter.value, 2)
        subscription.cancel()
    }

    func test_W2_08_retriesPauseWhileUnfocused() async throws {
        let env = TestEnv()
        env.focus.setFocused(false)
        let counter = Counter()
        let client = env.client
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["u"], queryFn: { _ in
                if counter.increment() < 3 { throw TestError() }
                return "data"
            }, gcTime: .infinite, retry: 3, retryDelay: 1, networkMode: .always))
        }
        await waitForSleepers(env.clock, 1)
        XCTAssertEqual(counter.value, 1, "the first attempt runs while unfocused")
        await env.advance(1)
        await waitUntil { env.client.getQueryState(["u"], as: String.self)?.fetchStatus == .paused }
        XCTAssertEqual(counter.value, 1, "the retry waits for focus, even with networkMode always")
        env.focus.setFocused(true)
        await waitForSleepers(env.clock, 1)
        await env.advance(1)
        let value = try await fetch.value
        XCTAssertEqual(value, "data")
        XCTAssertEqual(counter.value, 3)
    }

    func test_W2_09_retryAlways() async throws {
        let env = TestEnv()
        let counter = Counter()
        let client = env.client
        let fetch = Task {
            try await client.fetchQuery(QueryOptions<String>(queryKey: ["a"], queryFn: { _ in
                if counter.increment() < 6 { throw TestError() }
                return "ok"
            }, gcTime: .infinite, retry: .always, retryDelay: 1))
        }
        for _ in 0..<5 {
            await waitForSleepers(env.clock, 1)
            await env.advance(1)
        }
        let value = try await fetch.value
        XCTAssertEqual(value, "ok")
        XCTAssertEqual(counter.value, 6)
    }

    func test_W2_10_retryOnMount() async {
        let env = TestEnv()
        let counter = Counter()
        func options(_ retryOnMount: Bool?) -> QueryOptions<String> {
            QueryOptions(queryKey: ["r"], queryFn: { _ in counter.increment(); throw TestError() }, retryOnMount: retryOnMount)
        }
        _ = try? await env.client.fetchQuery(options(nil))
        XCTAssertEqual(counter.value, 1)
        let off = QueryObserver(client: env.client, options: options(false))
        XCTAssertEqual(off.result.fetchStatus, .idle)
        let first = off.subscribe()
        await settle()
        XCTAssertEqual(counter.value, 1, "retryOnMount false: no refetch of an errored query")
        first.cancel()
        let on = QueryObserver(client: env.client, options: options(nil))
        let second = on.subscribe()
        await waitUntil { counter.value == 2 }
        second.cancel()
    }

    func test_W2_11_isFetchedAfterMountAndIsEnabled() async {
        let env = TestEnv()
        env.client.setQueryData(["f"], "old")
        let observer = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["f"], queryFn: { _ in "new" }))
        XCTAssertTrue(observer.result.isFetched)
        XCTAssertFalse(observer.result.isFetchedAfterMount)
        XCTAssertTrue(observer.result.isEnabled)
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data == "new" }
        XCTAssertTrue(observer.result.isFetchedAfterMount)
        subscription.cancel()
        let disabled = QueryObserver(client: env.client, options: QueryOptions<String>(queryKey: ["f"], enabled: false))
        XCTAssertFalse(disabled.result.isEnabled)
        XCTAssertFalse(disabled.result.isFetchedAfterMount, "counts start when this observer started")
    }

    func test_W2_12_placeholderGetsPreviousQuery() async {
        let env = TestEnv()
        let previousKeys = Recorder<QueryKey?>()
        func options(_ id: Int) -> QueryOptions<String> {
            QueryOptions(queryKey: ["p", .int(id)], queryFn: { _ in "data\(id)" }, placeholderData: .function { data, query in
                previousKeys.append(query?.queryKey)
                return data
            })
        }
        let observer = QueryObserver(client: env.client, options: options(1))
        let subscription = observer.subscribe()
        await waitUntil { observer.result.data == "data1" }
        XCTAssertEqual(previousKeys.values.first, .some(nil), "first key: no previous query")
        observer.setOptions(options(2))
        XCTAssertTrue(observer.result.isPlaceholderData)
        XCTAssertEqual(observer.result.data, "data1")
        XCTAssertEqual(previousKeys.last, ["p", 1])
        await waitUntil { observer.result.data == "data2" }
        subscription.cancel()
    }

    func test_W2_13_structuralSharing() async throws {
        let env = TestEnv()
        let first = Ref("a")
        let next = Box(first)
        var options = QueryOptions<Ref>(queryKey: ["r"], queryFn: { _ in next.value })
        let observer = QueryObserver(client: env.client, options: options)
        let (results, subscription) = recordResults(observer)
        await waitUntil { observer.result.isSuccess }
        next.value = Ref("a")
        await observer.refetch()
        XCTAssertTrue(env.client.getQueryData(["r"], as: Ref.self) === first, "equal data keeps the old instance")
        XCTAssertTrue(results.values.compactMap(\.data).allSatisfy { $0 === first })

        options.structuralSharing = false
        observer.setOptions(options)
        let fresh = Ref("a")
        next.value = fresh
        await observer.refetch()
        XCTAssertTrue(env.client.getQueryData(["r"], as: Ref.self) === fresh, "false keeps the new instance")

        options.structuralSharing = .custom { old, new in Ref((old?.value ?? "") + new.value) }
        observer.setOptions(options)
        next.value = Ref("b")
        await observer.refetch()
        XCTAssertEqual(env.client.getQueryData(["r"], as: Ref.self)?.value, "ab", "a function merges")
        subscription.cancel()
    }

    func test_W2_14_queryHashAndQueryKeyHashFn() async throws {
        let env = TestEnv()
        env.client.setQueryData(["todos", ["page": 1, "sort": "new"]], "data")
        XCTAssertEqual(env.client.queryCache.find(["todos", ["sort": "new", "page": 1]])?.queryHash,
                       "[\"todos\",{\"page\":1,\"sort\":\"new\"}]")
        let byName: @Sendable (QueryKey) -> String = { key in
            if case .string(let name)? = key.parts.first { return name }
            return key.hash
        }
        let counter = Counter()
        let a = try await env.client.fetchQuery(QueryOptions<String>(
            queryKey: ["user", 1], queryFn: { _ in counter.increment(); return "one" }, staleTime: .infinite, queryKeyHashFn: byName
        ))
        let b = try await env.client.fetchQuery(QueryOptions<String>(
            queryKey: ["user", 2], queryFn: { _ in counter.increment(); return "two" }, staleTime: .infinite, queryKeyHashFn: byName
        ))
        XCTAssertEqual([a, b], ["one", "one"], "the same hash is the same entry")
        XCTAssertEqual(counter.value, 1)
        XCTAssertNotNil(env.client.queryCache.find(queryHash: "user"))
    }

    func test_W2_15_negativeDurationsAreInvalid() {
        XCTAssertFalse(QueryDuration.milliseconds(-1).isValid)
        XCTAssertTrue(QueryDuration.zero.isValid)
        XCTAssertTrue(QueryDuration.milliseconds(1000).isValid)
        XCTAssertTrue(QueryDuration.infinite.isValid)
    }

    func test_W2_16_refetchIntervalInBackground() async {
        let env = TestEnv()
        let counter = Counter()
        var options = QueryOptions<Int>(
            queryKey: ["bg"], queryFn: { _ in counter.increment() }, refetchInterval: 10, refetchIntervalInBackground: true
        )
        let observer = QueryObserver(client: env.client, options: options)
        let subscription = observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        env.focus.setFocused(false)
        await env.advance(10)
        await waitUntil { counter.value == 2 }
        options.refetchIntervalInBackground = false
        observer.setOptions(options)
        await env.advance(10)
        await settle()
        XCTAssertEqual(counter.value, 2, "D06 otherwise: no polling while unfocused")
        subscription.cancel()
    }
}

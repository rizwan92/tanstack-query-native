import Foundation
import XCTest
@testable import QueryNative

struct HTodo: Codable, Sendable, Equatable {
    let id: Int
    let text: String
}

struct HNewTodo: Codable, Sendable, Equatable {
    let text: String
}

struct HOptimistic: Codable, Sendable, Equatable {
    let optimisticTodo: HTodo
}

struct HNested: Codable, Sendable, Equatable {
    let key: [[String: Int]]
}

struct HPage: Codable, Sendable, Equatable {
    let items: [String]
    let next: Int
}

typealias HPages = InfiniteData<HPage, Int>

/// A client on a shared clock (TanStack tests share fake timers between clients).
@MainActor
func hydrationClient(
    _ clock: ManualQueryClock, online: OnlineManager = OnlineManager(),
    defaults: DefaultOptions = DefaultOptions(queries: QueryDefaults(retry: 0)),
    mutationCacheConfig: MutationCacheConfig = MutationCacheConfig()
) -> QueryClient {
    QueryClient(defaultOptions: defaults, clock: clock, onlineManager: online, mutationCacheConfig: mutationCacheConfig)
}

/// TanStack's `JSON.parse(JSON.stringify(dehydrated))`: a trip through the JSON codec.
func roundTrip(_ state: DehydratedState, _ codec: JSONDehydratedStateCodec) throws -> DehydratedState {
    try codec.decode(codec.encode(state))
}

/// Advances the clock 1 ms at a time until `done` holds (garbage-collection timers also sleep on the clock, so
/// counting sleepers cannot tell when a function sleeps).
@MainActor
func drive(_ clock: ManualQueryClock, limit: Int64 = 1000, file: StaticString = #filePath, line: UInt = #line, until done: () -> Bool) async {
    var spent: Int64 = 0
    await settle()
    while !done() {
        guard spent < limit else { return XCTFail("drive did not finish", file: file, line: line) }
        await clock.advance(by: 1)
        spent += 1
    }
}

/// Fetches `value` after sleeping `delay` ms on the shared clock.
@MainActor
func fetchAfter<T: Sendable>(
    _ client: QueryClient, _ clock: ManualQueryClock, _ key: QueryKey, delay: Int64, _ value: T
) async {
    let done = Box(false)
    let task = Task {
        _ = try? await client.fetchQuery(sleepingOptions(key, clock, delay: delay, value))
        done.value = true
    }
    await drive(clock) { done.value }
    await task.value
}

let iso2024 = Date(timeIntervalSince1970: 1_704_067_200) // 2024-01-01T00:00:00Z
let iso2024b = Date(timeIntervalSince1970: 1_704_153_600) // 2024-01-02T00:00:00Z

@Sendable func dateToString(_ value: any Sendable) -> any Sendable {
    (value as? Date).map { ISO8601DateFormatter().string(from: $0) } ?? value
}

@Sendable func stringToDate(_ value: any Sendable) -> any Sendable {
    (value as? String).flatMap { ISO8601DateFormatter().date(from: $0) } ?? value
}

/// Ports of TanStack `hydration.test.tsx`.
@MainActor
final class TQHydrationTests: XCTestCase {
    func test_TQ_hydration_1_dehydrateQueryWithoutCallbacks() throws {
        let env = TestEnv()
        env.client.setQueryData(["k"], "data")
        let query = try XCTUnwrap(env.client.queryCache.find(["k"]))
        let dehydrated = try XCTUnwrap(dehydrateQuery(query))
        XCTAssertEqual(dehydrated.queryHash, query.queryHash)
        XCTAssertEqual(dehydrated.queryKey, ["k"])
        XCTAssertEqual(dehydrated.state.data as? String, "data")
        XCTAssertEqual(dehydrated.state.status, .success)
        XCTAssertEqual(dehydrated.state.dataUpdatedAt, query.dataUpdatedAt)
        XCTAssertEqual(dehydrated.dehydratedAt, env.clock.now())
        XCTAssertEqual(dehydrated.queryType, .query)
    }

    func test_TQ_hydration_2_dehydrateQuerySerializesData() throws {
        let env = TestEnv()
        env.client.setQueryData(["k"], iso2024)
        let query = try XCTUnwrap(env.client.queryCache.find(["k"]))
        let calls = Counter()
        let dehydrated = try XCTUnwrap(dehydrateQuery(query) { value in
            calls.increment()
            return dateToString(value)
        })
        XCTAssertEqual(dehydrated.state.data as? String, "2024-01-01T00:00:00Z")
        XCTAssertEqual(calls.value, 1)
        XCTAssertEqual(env.client.getQueryData(["k"], as: Date.self), iso2024, "the cache keeps the original")
    }

    func test_TQ_hydration_4_serializableValuesRoundTrip() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        await fetchAfter(source, clock, ["string"], delay: 0, "string")
        await fetchAfter(source, clock, ["number"], delay: 0, 1)
        await fetchAfter(source, clock, ["boolean"], delay: 0, true)
        await fetchAfter(source, clock, ["array"], delay: 0, ["string", "0"])
        await fetchAfter(source, clock, ["nested"], delay: 0, HNested(key: [["nestedKey": 1]]))
        var codec = JSONDehydratedStateCodec()
        codec.register(["string"], as: String.self)
        codec.register(["number"], as: Int.self)
        codec.register(["boolean"], as: Bool.self)
        codec.register(["array"], as: [String].self)
        codec.register(["nested"], as: HNested.self)
        let parsed = try roundTrip(dehydrate(source), codec)

        let target = hydrationClient(clock)
        hydrate(target, parsed)
        XCTAssertEqual(target.getQueryData(["string"], as: String.self), "string")
        XCTAssertEqual(target.getQueryData(["number"], as: Int.self), 1)
        XCTAssertEqual(target.getQueryData(["boolean"], as: Bool.self), true)
        XCTAssertEqual(target.getQueryData(["array"], as: [String].self), ["string", "0"])
        XCTAssertEqual(target.getQueryData(["nested"], as: HNested.self), HNested(key: [["nestedKey": 1]]))

        let calls = Counter()
        func fresh<T: Sendable>(_ key: QueryKey, _ value: T) async {
            _ = try? await target.fetchQuery(QueryOptions<T>(queryKey: key, queryFn: { _ in calls.increment(); return value }, staleTime: 1000))
        }
        await fresh(["string"], "x")
        await fresh(["number"], 0)
        await fresh(["boolean"], false)
        await fresh(["array"], [String]())
        await fresh(["nested"], HNested(key: []))
        XCTAssertEqual(calls.value, 0, "hydrated data is fresh")
    }

    func test_TQ_hydration_5_shouldDehydrateQueryFalseExcludesQueries() async {
        let env = TestEnv()
        _ = try? await env.client.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "string" }))
        let dehydrated = dehydrate(env.client, options: DehydrateOptions(shouldDehydrateQuery: { _ in false }))
        XCTAssertTrue(dehydrated.queries.isEmpty)
    }

    func test_TQ_hydration_6_hydratedQueryUsesNewClientGcTime() async {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        _ = try? await source.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "string" }, gcTime: 50))
        let dehydrated = dehydrate(source)
        await clock.advance(by: 20)
        let target = hydrationClient(clock)
        hydrate(target, dehydrated)
        XCTAssertEqual(target.getQueryData(["k"], as: String.self), "string")
        await clock.advance(by: 100)
        XCTAssertEqual(target.getQueryData(["k"], as: String.self), "string", "the new client's gcTime (5 min) applies")
    }

    func test_TQ_hydration_7_hydrateDefaultOptionsApplyToQueries() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        _ = try? await source.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in "string" }))
        var codec = JSONDehydratedStateCodec()
        codec.register(["k"], as: String.self)
        let target = hydrationClient(clock)
        hydrate(target, try roundTrip(dehydrate(source), codec), options: HydrateOptions(queries: QueryDefaults(retry: 10)))
        let query = try XCTUnwrap(target.queryCache.query(["k"], as: String.self))
        guard case .count(10) = query.options.retry else { return XCTFail("retry 10, got \(query.options.retry)") }
    }

    func test_TQ_hydration_8_clientDehydrateAndHydrateDefaults() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock, defaults: DefaultOptions(
            queries: QueryDefaults(retry: 0), dehydrate: DehydrateOptions(shouldDehydrateQuery: { _ in true })
        ))
        _ = try? await source.fetchQuery(QueryOptions<String>(queryKey: ["k"], queryFn: { _ in throw TestError("error") }))
        let dehydrated = dehydrate(source)
        XCTAssertEqual(dehydrated.queries.count, 1)
        XCTAssertEqual(dehydrated.queries.first?.state.error as? TestError, TestError("error"))
        var codec = JSONDehydratedStateCodec()
        codec.register(["k"], as: String.self)
        let target = hydrationClient(clock, defaults: DefaultOptions(hydrate: HydrateOptions(queries: QueryDefaults(retry: 10))))
        hydrate(target, try roundTrip(dehydrate(source), codec), options: HydrateOptions(queries: QueryDefaults(gcTime: 10)))
        let query = try XCTUnwrap(target.queryCache.find(["k"]) as? CachedQuery<any Sendable>, "no data: not typed yet")
        guard case .count(10) = query.options.retry else { return XCTFail("retry from the client's hydrate defaults") }
        XCTAssertEqual(query.options.gcTime, 10, "gcTime from the call's defaults")
        XCTAssertEqual(query.state.status, .error)
        XCTAssertEqual((query.state.error as? PersistedError)?.message, String(describing: TestError("error")))
    }

    func test_TQ_hydration_9_clientMutationDehydrateAndHydrateDefaults() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock, defaults: DefaultOptions(dehydrate: DehydrateOptions(
            shouldDehydrateMutation: { ($0.anyState.data as? String) == "done" }
        )))
        _ = try await source.mutationCache.build(MutationOptions<String, Int, Void>(
            mutationKey: ["k"], mutationFn: { _, _ in "done" }
        )).execute(0)
        let dehydrated = dehydrate(source)
        XCTAssertEqual(dehydrated.mutations.count, 1)
        XCTAssertEqual(dehydrated.mutations.first?.state.data as? String, "done")
        var codec = JSONDehydratedStateCodec()
        codec.registerMutation(["k"], variables: Int.self, data: String.self)
        let target = hydrationClient(clock, defaults: DefaultOptions(hydrate: HydrateOptions(mutations: MutationDefaults(retry: 10))))
        hydrate(target, try roundTrip(dehydrated, codec), options: HydrateOptions(mutations: MutationDefaults(gcTime: 10)))
        let mutation = try XCTUnwrap(
            target.mutationCache.find(MutationFilters(mutationKey: ["k"])) as? CachedMutation<any Sendable, any Sendable, any Sendable>
        )
        guard case .count(10) = mutation.resolved.retry else { return XCTFail("retry 10") }
        XCTAssertEqual(mutation.resolved.gcTime, 10)
        XCTAssertEqual(mutation.state.data as? String, "done")
    }

    func test_TQ_hydration_10_complexKeysRoundTrip() async throws {
        let clock = ManualQueryClock()
        let key: QueryKey = ["k", ["key": ["string"], "key2": 0]]
        let source = hydrationClient(clock)
        await fetchAfter(source, clock, key, delay: 0, "string")
        var codec = JSONDehydratedStateCodec()
        codec.register(["k"], as: String.self)
        let target = hydrationClient(clock)
        hydrate(target, try roundTrip(dehydrate(source), codec))
        XCTAssertEqual(target.getQueryData(key, as: String.self), "string")
        let calls = Counter()
        _ = try? await target.fetchQuery(QueryOptions<String>(queryKey: key, queryFn: { _ in calls.increment(); return "x" }, staleTime: 100))
        XCTAssertEqual(calls.value, 0)
    }

    func test_TQ_hydration_11_onlySuccessfulQueriesByDefault() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        await fetchAfter(source, clock, ["success"], delay: 0, "success")
        let loading = Task { try? await source.fetchQuery(sleepingOptions(["loading"], clock, delay: 10_000, "loading")) }
        _ = try? await source.fetchQuery(QueryOptions<String>(queryKey: ["error"], queryFn: { _ in throw TestError() }))
        var codec = JSONDehydratedStateCodec()
        codec.register([], as: String.self)
        let target = hydrationClient(clock)
        hydrate(target, try roundTrip(dehydrate(source), codec))
        XCTAssertEqual(target.getQueryData(["success"], as: String.self), "success")
        XCTAssertNil(target.queryCache.find(["loading"]))
        XCTAssertNil(target.queryCache.find(["error"]))
        loading.cancel()
    }

    func test_TQ_hydration_12_shouldDehydrateQueryFilters() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        await fetchAfter(source, clock, ["string"], delay: 0, "string")
        await fetchAfter(source, clock, ["number"], delay: 0, 1)
        let dehydrated = dehydrate(source, options: DehydrateOptions(shouldDehydrateQuery: { $0.queryKey != ["string"] }))
        XCTAssertNil(dehydrated.queries.first { $0.queryKey == ["string"] })
        var codec = JSONDehydratedStateCodec()
        codec.register(["string"], as: String.self)
        codec.register(["number"], as: Int.self)
        let target = hydrationClient(clock)
        hydrate(target, try roundTrip(dehydrated, codec))
        XCTAssertNil(target.queryCache.find(["string"]))
        XCTAssertEqual(target.getQueryData(["number"], as: Int.self), 1)
    }

    func test_TQ_hydration_13_olderHydratedQueryDoesNotOverwrite() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        await fetchAfter(source, clock, ["k"], delay: 5, "string-older")
        var codec = JSONDehydratedStateCodec()
        codec.register(["k"], as: String.self)
        let parsed = try roundTrip(dehydrate(source), codec)
        let target = hydrationClient(clock)
        await fetchAfter(target, clock, ["k"], delay: 5, "string-newer")
        hydrate(target, parsed)
        XCTAssertEqual(target.getQueryData(["k"], as: String.self), "string-newer")
    }

    func test_TQ_hydration_14_newerHydratedQueryOverwrites() async throws {
        let clock = ManualQueryClock()
        let target = hydrationClient(clock)
        await fetchAfter(target, clock, ["k"], delay: 5, "string-older")
        let source = hydrationClient(clock)
        await fetchAfter(source, clock, ["k"], delay: 5, "string-newer")
        var codec = JSONDehydratedStateCodec()
        codec.register(["k"], as: String.self)
        hydrate(target, try roundTrip(dehydrate(source), codec))
        XCTAssertEqual(target.getQueryData(["k"], as: String.self), "string-newer")
    }

    func test_TQ_hydration_15_pausedMutationContinuesAfterHydration() async throws {
        let clock = ManualQueryClock()
        let serverOnline = OnlineManager()
        serverOnline.setOnline(false)
        let server = hydrationClient(clock, online: serverOnline)
        server.setMutationDefaults(["todo"], MutationDefaults(
            mutationFn: { _, _ in throw TestError("offline") }, retry: 3, retryDelay: 10
        ))
        let observer = MutationObserver(client: server, options: MutationOptions<HTodo, HNewTodo, HOptimistic>(
            mutationKey: ["todo"],
            onMutate: { variables, _ in HOptimistic(optimisticTodo: HTodo(id: 1, text: variables.text)) }
        ))
        observer.mutate(HNewTodo(text: "text"))
        await waitUntil { observer.isPaused && observer.state.context != nil }
        var codec = JSONDehydratedStateCodec()
        codec.registerMutation(["todo"], variables: HNewTodo.self, data: HTodo.self, context: HOptimistic.self)
        let parsed = try roundTrip(dehydrate(server), codec)
        server.clear()

        let addTodo = Counter()
        let onMutate = Counter()
        let successes = Recorder<String>()
        let clients = Recorder<ObjectIdentifier>()
        let client = hydrationClient(clock, mutationCacheConfig: MutationCacheConfig(
            onMutate: { _, _, _ in onMutate.increment() },
            onSuccess: { data, variables, onMutateResult, _, context in
                successes.append("\(data) \(variables) \(onMutateResult.map { "\($0)" } ?? "nil") \(context.mutationKey.map { "\($0)" } ?? "nil")")
                clients.append(ObjectIdentifier(context.client))
            }
        ))
        client.setMutationDefaults(["todo"], MutationDefaults(
            mutationFn: { variables, _ in
                addTodo.increment()
                return HTodo(id: 2, text: (variables as! HNewTodo).text)
            },
            retry: 3, retryDelay: 10
        ))
        hydrate(client, parsed)
        await client.resumePausedMutations()
        XCTAssertEqual(addTodo.value, 1)
        XCTAssertEqual(onMutate.value, 0, "a restored mutation does not run onMutate again")
        XCTAssertEqual(successes.values, [
            "\(HTodo(id: 2, text: "text")) \(HNewTodo(text: "text")) \(HOptimistic(optimisticTodo: HTodo(id: 1, text: "text"))) [\"todo\"]",
        ])
        XCTAssertEqual(clients.values, [ObjectIdentifier(client)])
    }

    func test_TQ_hydration_16_shouldDehydrateMutationFalseExcludesMutations() async {
        let env = TestEnv()
        env.online.setOnline(false)
        env.client.setMutationDefaults(["k"], MutationDefaults(mutationFn: { _, _ in throw TestError("offline") }, retry: 0))
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(mutationKey: ["k"]))
        observer.mutate("text")
        await waitUntil { observer.isPaused }
        XCTAssertTrue(dehydrate(env.client, options: DehydrateOptions(shouldDehydrateMutation: { _ in false })).mutations.isEmpty)
    }

    func test_TQ_hydration_17_mutationBetweenRetriesIsNotDehydrated() async {
        let env = TestEnv()
        env.client.setMutationDefaults(["k"], MutationDefaults(
            mutationFn: { _, _ in throw TestError("offline") }, retry: 1, retryDelay: 20
        ))
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(mutationKey: ["k"]))
        observer.mutate("text")
        await waitForSleepers(env.clock, 1)
        XCTAssertTrue(dehydrate(env.client).mutations.isEmpty, "waiting for a retry is not paused")
        await env.advance(30)
        await waitUntil { observer.isError }
    }

    func test_TQ_hydration_18_emptyStatesHydrate() {
        let env = TestEnv()
        hydrate(env.client, DehydratedState(mutations: []))
        hydrate(env.client, DehydratedState())
        hydrate(env.client, DehydratedState(queries: []))
        XCTAssertTrue(env.client.queryCache.getAll().isEmpty)
    }

    func test_TQ_hydration_19_hydratedRunningQueryIsIdle() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        let calls = Counter()
        let gate = Latch()
        let options = QueryOptions<String>(queryKey: ["k"], queryFn: { _ in
            if calls.increment() > 1 { try await gate.wait() }
            return "string"
        })
        _ = try await source.fetchQuery(options)
        let refetch = Task { await source.refetchQueries(["k"]) }
        await waitUntil { source.queryCache.find(["k"])?.fetchStatus == .fetching }
        let dehydrated = dehydrate(source)
        gate.open()
        XCTAssertEqual(dehydrated.queries.first { $0.queryKey == ["k"] }?.state.fetchStatus, .fetching)
        var codec = JSONDehydratedStateCodec()
        codec.register(["k"], as: String.self)
        let target = hydrationClient(clock)
        hydrate(target, try roundTrip(dehydrated, codec))
        XCTAssertEqual(target.queryCache.find(["k"])?.fetchStatus, .idle)
        await refetch.value
    }

    func test_TQ_hydration_20_queryMetaRoundTrip() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        _ = try? await source.fetchQuery(QueryOptions<String>(queryKey: ["meta"], queryFn: { _ in "meta" }, meta: ["some": "meta"]))
        _ = try? await source.fetchQuery(QueryOptions<String>(queryKey: ["noMeta"], queryFn: { _ in "no-meta" }))
        let dehydrated = dehydrate(source)
        XCTAssertEqual(dehydrated.queries.first { $0.queryKey == ["meta"] }?.meta?["some"] as? String, "meta")
        XCTAssertNil(dehydrated.queries.first { $0.queryKey == ["noMeta"] }?.meta)
        var codec = JSONDehydratedStateCodec()
        codec.register([], as: String.self)
        let target = hydrationClient(clock)
        hydrate(target, try roundTrip(dehydrated, codec))
        XCTAssertEqual(target.queryCache.find(["meta"])?.meta?["some"] as? String, "meta")
        XCTAssertNil(target.queryCache.find(["noMeta"])?.meta)
    }

    func test_TQ_hydration_21_mutationMetaRoundTrip() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        _ = try await source.mutationCache.build(MutationOptions<String, Int, Void>(
            mutationKey: ["meta"], mutationFn: { _, _ in "meta" }, meta: ["some": "meta"]
        )).execute(0)
        _ = try await source.mutationCache.build(MutationOptions<String, Int, Void>(
            mutationKey: ["noMeta"], mutationFn: { _, _ in "no-meta" }
        )).execute(0)
        let dehydrated = dehydrate(source, options: DehydrateOptions(shouldDehydrateMutation: { _ in true }))
        XCTAssertEqual(dehydrated.mutations[0].meta?["some"] as? String, "meta")
        XCTAssertNil(dehydrated.mutations[1].meta)
        var codec = JSONDehydratedStateCodec()
        codec.registerMutation([], variables: Int.self, data: String.self)
        let target = hydrationClient(clock)
        hydrate(target, try roundTrip(dehydrated, codec))
        XCTAssertEqual(target.mutationCache.find(MutationFilters(mutationKey: ["meta"]))?.meta?["some"] as? String, "meta")
        XCTAssertNil(target.mutationCache.find(MutationFilters(mutationKey: ["noMeta"]))?.meta)
    }

    func test_TQ_hydration_22_hydratingExistingQueryKeepsFetchStatus() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        await fetchAfter(source, clock, ["k"], delay: 10, "string")
        let dehydrated = dehydrate(source)
        XCTAssertEqual(dehydrated.queries.first?.state.fetchStatus, .idle)
        var codec = JSONDehydratedStateCodec()
        codec.register(["k"], as: String.self)
        let target = hydrationClient(clock)
        let done = Box(false)
        let running = Task {
            _ = try? await target.fetchQuery(sleepingOptions(["k"], clock, delay: 10, "string" as String))
            done.value = true
        }
        await waitUntil { target.queryCache.find(["k"])?.fetchStatus == .fetching }
        hydrate(target, try roundTrip(dehydrated, codec))
        XCTAssertEqual(target.queryCache.find(["k"])?.fetchStatus, .fetching)
        XCTAssertEqual(target.getQueryData(["k"], as: String.self), "string")
        await drive(clock) { done.value }
        await running.value
        XCTAssertEqual(target.queryCache.find(["k"])?.fetchStatus, .idle)
    }

    func test_TQ_hydration_23_mutationScopeRoundTrip() async throws {
        let env = TestEnv()
        env.online.setOnline(false)
        let observer = MutationObserver(client: env.client, options: MutationOptions<String, String, Void>(
            mutationKey: ["k"], mutationFn: { _, _ in "mutation" }, scope: "scope"
        ))
        observer.mutate("vars")
        let dehydrated = dehydrate(env.client)
        XCTAssertEqual(dehydrated.mutations.first?.scope, "scope")
        var codec = JSONDehydratedStateCodec()
        codec.registerMutation(["k"], variables: String.self, data: String.self)
        let target = hydrationClient(env.clock)
        hydrate(target, try roundTrip(dehydrated, codec))
        XCTAssertEqual(target.mutationCache.getAll().first?.scope, "scope")
    }

    func test_TQ_hydration_27_transformsResolvedQueryData() async {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock, defaults: DefaultOptions(
            dehydrate: DehydrateOptions(shouldDehydrateQuery: { _ in true }, serializeData: dateToString)
        ))
        await fetchAfter(source, clock, ["k"], delay: 0, iso2024)
        let dehydrated = dehydrate(source)
        XCTAssertEqual(dehydrated.queries.first?.state.data as? String, "2024-01-01T00:00:00Z")
        let target = hydrationClient(clock, defaults: DefaultOptions(hydrate: HydrateOptions(deserializeData: stringToDate)))
        hydrate(target, dehydrated)
        XCTAssertEqual(target.getQueryData(["k"], as: Date.self), iso2024)
    }

    func test_TQ_hydration_28_newerTransformedQueryOverwrites() async {
        let clock = ManualQueryClock()
        let target = hydrationClient(clock, defaults: DefaultOptions(hydrate: HydrateOptions(deserializeData: stringToDate)))
        await fetchAfter(target, clock, ["k"], delay: 5, iso2024)
        let source = hydrationClient(clock, defaults: DefaultOptions(
            dehydrate: DehydrateOptions(shouldDehydrateQuery: { _ in true }, serializeData: dateToString)
        ))
        await fetchAfter(source, clock, ["k"], delay: 10, iso2024b)
        hydrate(target, dehydrate(source))
        XCTAssertEqual(target.getQueryData(["k"], as: Date.self), iso2024b)
    }

    // MARK: Infinite queries

    private func pages(_ key: QueryKey, _ clock: ManualQueryClock, calls: Counter? = nil) -> InfiniteQueryOptions<HPage, Int> {
        InfiniteQueryOptions<HPage, Int>(
            queryKey: key, initialPageParam: 0, getNextPageParam: { last, _, _, _ in last.next },
            queryFn: { context in
                calls?.increment()
                try await clock.sleep(milliseconds: 10)
                return HPage(items: ["page-\(context.pageParam)"], next: context.pageParam + 1)
            }
        )
    }

    private func fetchPages(
        _ client: QueryClient, _ clock: ManualQueryClock, _ options: InfiniteQueryOptions<HPage, Int>, pages: Int? = nil
    ) async throws -> HPages {
        let done = Box(false)
        let task = Task {
            defer { done.value = true }
            return try await client.fetchInfiniteQuery(options, pages: pages)
        }
        await drive(clock) { done.value }
        return try await task.value
    }

    func test_TQ_hydration_36_infiniteQueryTypeIsDehydrated() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        _ = try await fetchPages(source, clock, pages(["feed"], clock))
        let dehydrated = dehydrate(source)
        XCTAssertEqual(dehydrated.queries.first?.queryType, .infinite)
        let target = hydrationClient(clock)
        hydrate(target, dehydrated)
        XCTAssertEqual(target.getQueryData(["feed"], as: HPages.self), HPages(pages: [HPage(items: ["page-0"], next: 1)], pageParams: [0]))
    }

    func test_TQ_hydration_37_hydratedInfiniteQueryRefetchesPages() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        _ = try await fetchPages(source, clock, pages(["feed"], clock))
        let target = hydrationClient(clock)
        hydrate(target, dehydrate(source))
        let result = try await fetchPages(target, clock, pages(["feed"], clock))
        XCTAssertEqual(result.pages.count, 1)
        XCTAssertEqual(result.pageParams.count, 1)
    }

    func test_TQ_hydration_38_infiniteTypeSurvivesRoundTrip() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        _ = try await fetchPages(source, clock, pages(["feed"], clock))
        let dehydrated = dehydrate(source)
        XCTAssertEqual(dehydrated.queries.first?.queryType, .infinite)
        var codec = JSONDehydratedStateCodec()
        codec.register(["feed"], as: HPages.self)
        let target = hydrationClient(clock)
        hydrate(target, try roundTrip(dehydrated, codec))
        XCTAssertEqual(target.queryCache.find(["feed"])?.queryType, .infinite)
    }

    func test_TQ_hydration_39_refetchAfterHydrationKeepsPagesStructure() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        _ = try await fetchPages(source, clock, pages(["feed"], clock))
        var codec = JSONDehydratedStateCodec()
        codec.register(["feed"], as: HPages.self)
        let target = hydrationClient(clock)
        hydrate(target, try roundTrip(dehydrate(source), codec))
        let before = target.getQueryData(["feed"], as: HPages.self)
        XCTAssertEqual(before?.pages.count, 1)
        XCTAssertEqual(before?.pageParams.count, 1)
        let result = try await fetchPages(target, clock, pages(["feed"], clock))
        XCTAssertEqual(result, HPages(pages: [HPage(items: ["page-0"], next: 1)], pageParams: [0]))
    }

    func test_TQ_hydration_40_infiniteTypeKeptAfterSetOptions() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        _ = try await fetchPages(source, clock, pages(["feed"], clock))
        let target = hydrationClient(clock)
        hydrate(target, dehydrate(source))
        let query = try XCTUnwrap(target.queryCache.query(["feed"], as: HPages.self))
        XCTAssertEqual(query.queryType, .infinite)
        query.setOptions(target.resolve(QueryOptions<HPages>(queryKey: ["feed"])))
        XCTAssertEqual(query.queryType, .infinite)
    }

    func test_TQ_hydration_41_refetchAfterHydrationRestoresAllPages() async throws {
        let clock = ManualQueryClock()
        let source = hydrationClient(clock)
        _ = try await fetchPages(source, clock, pages(["feed"], clock), pages: 2)
        var codec = JSONDehydratedStateCodec()
        codec.register(["feed"], as: HPages.self)
        let target = hydrationClient(clock)
        hydrate(target, try roundTrip(dehydrate(source), codec))
        XCTAssertEqual(target.getQueryData(["feed"], as: HPages.self)?.pages.count, 2)
        let result = try await fetchPages(target, clock, pages(["feed"], clock), pages: 2)
        XCTAssertEqual(result, HPages(
            pages: [HPage(items: ["page-0"], next: 1), HPage(items: ["page-1"], next: 2)], pageParams: [0, 1]
        ))
    }
}

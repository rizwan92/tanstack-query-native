import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Mutation options whose function sleeps `delay` ms on `clock`, then returns "data".
private func umsSleeping(
    _ key: QueryKey?, _ clock: ManualQueryClock, delay: Int64
) -> MutationOptions<String, Int, Void> {
    MutationOptions<String, Int, Void>(mutationKey: key, mutationFn: { _, _ in
        try await clock.sleep(milliseconds: delay)
        return "data"
    })
}

/// Ports of react-query `useMutationState.test.tsx` (commit 40991b1) to `@IsMutating` and `@MutationStates`.
@MainActor
final class RQUseMutationStateTests: XCTestCase {
    // MARK: useIsMutating

    func test_RQ_useMutationState_1_countsPendingMutations() async {
        let env = SUIEnv()
        let log = RenderLog<Int>()
        var mutate1: MutationObserver<String, Int, Void>?
        var mutate2: MutationObserver<String, Int, Void>?
        let host = await env.mount {
            VStack {
                IsMutatingProbe { log.append($0) }
                MutationProbe(umsSleeping(["m1"], env.clock, delay: 50)) { mutate1 = $0 }
                MutationProbe(umsSleeping(["m2"], env.clock, delay: 10)) { mutate2 = $0 }
            }
        }
        XCTAssertEqual(log.last, 0)
        mutate1?.mutate(1)
        await env.advance(10, host: host)
        XCTAssertEqual(log.last, 1)
        mutate2?.mutate(2)
        await env.advance(1, host: host)
        XCTAssertEqual(log.last, 2)
        await env.advance(10, host: host)
        XCTAssertEqual(log.last, 1)
        await env.advance(30, host: host)
        XCTAssertEqual(log.last, 0)
        XCTAssertEqual(log.distinct { $0 }, [0, 1, 2, 1, 0])
    }

    func test_RQ_useMutationState_2_updatesWhenTheClientIsCleared() async {
        let env = SUIEnv()
        let log = RenderLog<Int>()
        var mutation: MutationObserver<String, Int, Void>?
        let host = await env.mount {
            VStack {
                MutationProbe(umsSleeping(nil, env.clock, delay: 1000)) { mutation = $0 }
                IsMutatingProbe { log.append($0) }
            }
        }
        mutation?.mutate(1)
        await env.advance(1, host: host)
        XCTAssertEqual(log.last, 1)
        env.client.clear()
        await env.advance(1, host: host)
        XCTAssertEqual(env.client.isMutating(), 0)
        XCTAssertEqual(log.last, 0)
        await env.advance(1000, host: host)
    }

    func test_RQ_useMutationState_3_filtersByMutationKey() async {
        let env = SUIEnv()
        let log = RenderLog<Int>()
        var mutate1: MutationObserver<String, Int, Void>?
        var mutate2: MutationObserver<String, Int, Void>?
        let host = await env.mount {
            VStack {
                IsMutatingProbe(MutationFilters(mutationKey: ["key1"])) { log.append($0) }
                MutationProbe(umsSleeping(["key1"], env.clock, delay: 100)) { mutate1 = $0 }
                MutationProbe(umsSleeping(["key2"], env.clock, delay: 100)) { mutate2 = $0 }
            }
        }
        XCTAssertEqual(log.last, 0)
        mutate1?.mutate(1)
        mutate2?.mutate(2)
        await env.advance(1, host: host)
        XCTAssertEqual(log.last, 1)
        await env.advance(100, host: host)
        XCTAssertEqual(log.last, 0)
        XCTAssertFalse(log.values.contains(2))
    }

    func test_RQ_useMutationState_6_isMutatingUpdatesWhenFiltersChangeWithoutCacheUpdate() async {
        let env = SUIEnv()
        let mutation = env.client.mutationCache.build(umsSleeping(["key"], env.clock, delay: 100))
        Task { _ = try? await mutation.execute(1) }
        await ManualQueryClock.settle(50)
        let key = Props<QueryKey>(["key"])
        let log = RenderLog<Int>()
        let host = await env.mount {
            Driven(props: key) { key in IsMutatingProbe(MutationFilters(mutationKey: key)) { log.append($0) } }
        }
        XCTAssertEqual(log.last, 1)
        key.value = ["other"]
        await host.render()
        XCTAssertEqual(log.last, 0)
        await env.advance(100, host: host)
    }

    // MARK: useMutationState

    func test_RQ_useMutationState_7_updatesWhenFiltersChangeWithoutCacheUpdate() async {
        let env = SUIEnv()
        let cache = env.client.mutationCache
        _ = cache.build(MutationOptions<String, Int, Void>(mutationKey: ["key1"]))
        _ = cache.build(MutationOptions<String, Int, Void>(mutationKey: ["key2"]))
        let events = Counter()
        let subscription = cache.subscribe { (_: MutationCacheEvent) in events.increment() }
        let key = Props<QueryKey>(["key1"])
        let log = RenderLog<[QueryKey?]>()
        let host = await env.mount {
            Driven(props: key) { key in
                MutationStatesProbe(MutationStates(MutationFilters(mutationKey: key), select: { $0.mutationKey })) {
                    log.append($0)
                }
            }
        }
        XCTAssertEqual(log.last, [["key1"]])
        key.value = ["key2"]
        await host.render()
        XCTAssertEqual(log.last, [["key2"]])
        key.value = ["unknown"]
        await host.render()
        XCTAssertEqual(log.last, [])
        XCTAssertEqual(events.value, 0)
        subscription.cancel()
    }

    func test_RQ_useMutationState_8_updatesWhenSelectChangesWithoutCacheUpdate() async {
        let env = SUIEnv()
        _ = env.client.mutationCache.build(MutationOptions<String, Int, Void>(mutationKey: ["key"]))
        let useStatus = Props(false)
        let log = RenderLog<[String]>()
        let host = await env.mount {
            Driven(props: useStatus) { useStatus in
                MutationStatesProbe(MutationStates(select: { mutation -> String in
                    useStatus ? "\(mutation.status)" : "\(mutation.mutationKey.map { "\($0)" } ?? "nil")"
                })) { log.append($0) }
            }
        }
        let key: QueryKey = ["key"]
        XCTAssertEqual(log.last, ["\(key)"])
        useStatus.value = true
        await host.render()
        XCTAssertEqual(log.last, ["\(MutationStatus.idle)"])
    }

    func test_RQ_useMutationState_9_recomputesOnRerenderWithStableFiltersAndSelect() async {
        let env = SUIEnv()
        let cache = env.client.mutationCache
        _ = cache.build(MutationOptions<String, Int, Void>(mutationKey: ["key"]))
        // Stands in for the silently changed `meta` of the React test: select reads a value no cache event announces.
        let time = Box(0)
        let events = Counter()
        let subscription = cache.subscribe { (_: MutationCacheEvent) in events.increment() }
        let filters = MutationFilters(mutationKey: ["key"])
        let select: @MainActor (any AnyMutation) -> Date = { _ in Date(timeIntervalSince1970: Double(time.value) / 1000) }
        let tick = Props(0)
        let log = RenderLog<[Date]>()
        let host = await env.mount {
            Driven(props: tick) { tick in
                // The closure captures `tick`, so the probe is a new input and re-renders (React `rerender`).
                MutationStatesProbe(MutationStates(filters, select: select)) { log.append($0); _ = tick }
            }
        }
        XCTAssertEqual(log.last, [Date(timeIntervalSince1970: 0)])
        time.value = 1000
        tick.value = 1
        await host.render()
        XCTAssertEqual(log.last, [Date(timeIntervalSince1970: 1)])
        XCTAssertEqual(events.value, 0)
        subscription.cancel()
    }

    func test_RQ_useMutationState_10_rendersSelectorResultsThatChangeWithProps() async {
        let env = SUIEnv()
        _ = env.client.mutationCache.build(MutationOptions<String, Int, Void>(mutationKey: ["key"]))
        let time = Props(0.0)
        let log = RenderLog<[Date]>()
        let host = await env.mount {
            Driven(props: time) { time in
                MutationStatesProbe(MutationStates(MutationFilters(mutationKey: ["key"]), select: { _ in
                    Date(timeIntervalSince1970: time)
                })) { log.append($0) }
            }
        }
        XCTAssertEqual(log.last, [Date(timeIntervalSince1970: 0)])
        time.value = 1
        await host.render()
        XCTAssertEqual(log.last, [Date(timeIntervalSince1970: 1)])
    }

    func test_RQ_useMutationState_11_updatesDateSelectorResultsWhenMutationStateChanges() async {
        let env = SUIEnv()
        let log = RenderLog<[Date]>()
        var mutation: MutationObserver<String, Int, Void>?
        let host = await env.mount {
            VStack {
                MutationProbe(umsSleeping(["key"], env.clock, delay: 10)) { mutation = $0 }
                MutationStatesProbe(MutationStates(MutationFilters(mutationKey: ["key"]), select: { mutation in
                    Date(timeIntervalSince1970: mutation.status == .success ? 1 : 0)
                })) { log.append($0) }
            }
        }
        XCTAssertEqual(log.last, [])
        mutation?.mutate(1)
        await env.advance(1, host: host)
        XCTAssertEqual(log.last, [Date(timeIntervalSince1970: 0)])
        await env.advance(10, host: host)
        XCTAssertEqual(log.last, [Date(timeIntervalSince1970: 1)])
    }

    func test_RQ_useMutationState_12_updatesWhenOnlyTheMutationStateChanges() async {
        let env = SUIEnv()
        let log = RenderLog<[MutationStatus]>()
        var mutation: MutationObserver<String, Int, Void>?
        let host = await env.mount {
            VStack {
                MutationStatesProbe(MutationStates(MutationFilters(mutationKey: ["key"]), select: { $0.status })) {
                    log.append($0)
                }
                MutationProbe(umsSleeping(["key"], env.clock, delay: 10)) { mutation = $0 }
            }
        }
        XCTAssertEqual(log.last, [])
        mutation?.mutate(1)
        await env.advance(1, host: host)
        XCTAssertEqual(log.last, [.pending])
        await env.advance(10, host: host)
        XCTAssertEqual(log.last, [.success])
        XCTAssertEqual(log.distinct { $0 }, [[], [.pending], [.success]])
    }

    func test_RQ_useMutationState_13_preservesTheResultWithStableAndInlineInputs() async {
        for inline in [false, true] {
            let env = SUIEnv()
            _ = env.client.mutationCache.build(MutationOptions<String, Int, Void>(mutationKey: ["key"]))
            let filters = MutationFilters(status: .idle)
            let select: @MainActor (any AnyMutation) -> QueryKey? = { $0.mutationKey }
            let tick = Props(0)
            let changes = Counter()
            let host = await env.mount {
                Driven(props: tick) { _ in
                    UMSChangeProbe(
                        inline ? MutationStates(MutationFilters(status: .idle), select: { select($0) })
                            : MutationStates(filters, select: select)
                    ) { _ in changes.increment() }
                }
            }
            XCTAssertEqual(changes.value, 1, "inline: \(inline)")
            tick.value = 1
            await host.render()
            XCTAssertEqual(changes.value, 1, "an equal result is not a change, inline: \(inline)")
        }
    }

    func test_RQ_useMutationState_14_readsFromAChangedClient() async {
        let env1 = SUIEnv()
        let env2 = SUIEnv()
        _ = env1.client.mutationCache.build(MutationOptions<String, Int, Void>(mutationKey: ["key1"]))
        _ = env2.client.mutationCache.build(MutationOptions<String, Int, Void>(mutationKey: ["key2"]))
        let reads = Counter()
        let filters = MutationFilters(predicate: { _ in reads.increment(); return true })
        let client = Props(env1.client)
        let log = RenderLog<[QueryKey?]>()
        let host = ViewHost(Driven(props: client) { client in
            MutationStatesProbe(MutationStates(filters, select: { $0.mutationKey })) { log.append($0) }
                .queryClient(client, wirePlatform: false)
        })
        await host.render()
        XCTAssertEqual(log.last, [["key1"]])
        client.value = env2.client
        await host.render()
        XCTAssertEqual(log.last, [["key2"]])
        // The old client's cache is no longer watched: a new mutation there does not re-read.
        let before = reads.value
        _ = env1.client.mutationCache.build(MutationOptions<String, Int, Void>(mutationKey: ["key3"]))
        await host.render()
        XCTAssertEqual(reads.value, before)
        // The new one is.
        _ = env2.client.mutationCache.build(MutationOptions<String, Int, Void>(mutationKey: ["key4"]))
        await host.render()
        XCTAssertEqual(log.last, [["key2"], ["key4"]])
    }

    func test_RQ_useMutationState_15_removesSuccessfulMutationsWhenTheClientIsCleared() async {
        let env = SUIEnv()
        let log = RenderLog<[String?]>()
        var mutation: MutationObserver<String, Int, Void>?
        let host = await env.mount {
            VStack {
                MutationProbe(MutationOptions<String, Int, Void>(mutationFn: { _, _ in "saved" })) { mutation = $0 }
                MutationStatesProbe(MutationStates(MutationFilters(status: .success), select: {
                    $0.anyState.data as? String
                })) { log.append($0) }
            }
        }
        mutation?.mutate(1)
        await env.advance(1, host: host)
        XCTAssertEqual(log.last, ["saved"])
        env.client.clear()
        await env.advance(1, host: host)
        XCTAssertTrue(env.client.mutationCache.getAll().isEmpty)
        XCTAssertEqual(log.last, [])
    }

    func test_RQ_useMutationState_16_returnsVariablesAfterCallingMutate() async {
        let env = SUIEnv()
        let variables = RenderLog<[Int?]>()
        let data = RenderLog<String?>()
        var mutation: MutationObserver<String, Int, Void>?
        let host = await env.mount {
            VStack {
                MutationStatesProbe(MutationStates(MutationFilters(mutationKey: ["mutation"], status: .pending), select: {
                    $0.anyState.variables as? Int
                })) { variables.append($0) }
                MutationProbe(MutationOptions<String, Int, Void>(mutationKey: ["mutation"], mutationFn: { [clock = env.clock] input, _ in
                    try await clock.sleep(milliseconds: 150)
                    return "data\(input)"
                })) { observer in
                    mutation = observer
                    data.append(observer.data)
                }
            }
        }
        XCTAssertEqual(data.last, .some(nil))
        XCTAssertEqual(variables.last, [])
        mutation?.mutate(1)
        await env.advance(1, host: host)
        XCTAssertEqual(variables.last, [1])
        await env.advance(150, host: host)
        XCTAssertEqual(data.last, "data1")
        XCTAssertEqual(variables.last, [])
    }

    func test_RQ_useMutationState_17_keepsPendingVariablesUntilOnSuccessQueryDataRenders() async {
        let env = SUIEnv()
        let client = env.client
        let frames = UMSFrames()
        var mutation: MutationObserver<String, String, Void>?
        let host = await env.mount {
            VStack {
                QueryProbe(sleepingOptions(["todos"], env.clock, delay: 10) { _ in ["a"] }) { result, _ in
                    frames.todos = result.data ?? []
                    frames.commit()
                }
                MutationStatesProbe(MutationStates(MutationFilters(mutationKey: ["add"], status: .pending), select: {
                    $0.anyState.variables as? String ?? ""
                })) { pending in
                    frames.saving = pending
                    frames.commit()
                }
                MutationProbe(MutationOptions<String, String, Void>(mutationKey: ["add"], mutationFn: { [clock = env.clock] todo, _ in
                    try await clock.sleep(milliseconds: 10)
                    return todo
                }, onSuccess: { todo, _, _, _ in
                    client.setQueryData(["todos"], as: [String].self) { old in (old ?? []) + [todo] }
                })) { mutation = $0 }
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(frames.todos, ["a"])
        mutation?.mutate("b")
        await env.advance(0, host: host)
        XCTAssertEqual(frames.saving, ["b"])

        frames.log.removeAll()
        await env.advance(11, host: host)
        XCTAssertTrue(frames.todos.contains("b"))
        XCTAssertFalse(frames.saving.contains("b"))
        XCTAssertFalse(frames.log.isEmpty)
        XCTAssertEqual(frames.log.filter { !$0.saving.contains("b") && !$0.todos.contains("b") }.count, 0,
                       "every frame shows b as pending or as query data")
    }
}

/// What row 17's views showed most recently; `commit()` records one frame after each body.
@MainActor
private final class UMSFrames {
    var todos: [String] = []
    var saving: [String] = []
    var log: [(todos: [String], saving: [String])] = []
    func commit() { log.append((todos, saving)) }
}

/// Calls `onChange` when the `@MutationStates` value changes (React `useEffect(..., [result])`), and once at first.
private struct UMSChangeProbe<Result: Equatable>: View {
    var states: MutationStates<Result>
    let onChange: @MainActor ([Result]) -> Void

    init(_ wrapper: MutationStates<Result>, onChange: @escaping @MainActor ([Result]) -> Void) {
        states = wrapper
        self.onChange = onChange
    }

    var body: some View {
        Text(verbatim: "\(states.wrappedValue.count)")
            .onChange(of: states.wrappedValue, initial: true) { _, value in onChange(value) }
    }
}

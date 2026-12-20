import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

private func uqText(_ results: [QueryResult<Int>]) -> String {
    results.map { $0.data.map(String.init) ?? "nil" }.joined(separator: ",")
}

private struct UQCombined: Equatable {
    var combined = true
    var res: String
}

/// Ports of react-query `useQueries.test.tsx` (commit 40991b1) to `@Queries`.
@MainActor
final class RQUseQueriesTests: XCTestCase {
    func test_RQ_useQueries_1_settlesAfterFetchedDataReachesInlineSelector() async {
        for throwing in [false, true] {
            let env = SUIEnv()
            let renders = Counter()
            let log = RenderLog<String>()
            let options = sleepingOptions(["inline"], env.clock, delay: 10) { _ in "fetched" }
            let entry = QueriesEntry<Set<String>>(options) { value in
                if throwing { throw TestError(value + " with a select error") }
                return Set([value])
            }
            let host = await env.mount {
                QueriesProbe(Queries([entry])) { results, _ in
                    renders.increment()
                    let result = results[0]
                    let text = (result.error as? TestError)?.message
                        ?? result.data.map { $0.sorted().joined(separator: ",") } ?? "pending"
                    log.append(text)
                }
            }
            XCTAssertEqual(log.last, "pending")
            for _ in 0..<3 { await env.advance(5, host: host) }
            XCTAssertEqual(log.last, throwing ? "fetched with a select error" : "fetched", "throws: \(throwing)")
            let settled = renders.value
            for _ in 0..<3 { await env.advance(5, host: host) }
            XCTAssertEqual(renders.value, settled, "no renders after settling, throws: \(throwing)")
        }
    }

    func test_RQ_useQueries_2_returnsTheCorrectStates() async {
        let env = SUIEnv()
        let log = RenderLog<String>()
        let host = await env.mount {
            QueriesProbe(Queries([
                sleepingOptions(["k1"], env.clock, delay: 10) { _ in 1 },
                sleepingOptions(["k2"], env.clock, delay: 200) { _ in 2 },
            ])) { results, _ in log.append(uqText(results)) }
        }
        await env.advance(201, host: host)
        XCTAssertEqual(log.last, "1,2")
        XCTAssertEqual(log.distinct { $0 }, ["nil,nil", "1,nil", "1,2"])
    }

    func test_RQ_useQueries_4_tracksResults() async {
        let env = SUIEnv()
        let count = Counter()
        let log = RenderLog<String>()
        var latest: [QueryResult<Int>] = []
        let host = await env.mount {
            QueriesProbe(Queries([
                QueryOptions<Int>(queryKey: ["track"], queryFn: { [clock = env.clock] _ in
                    try await clock.sleep(milliseconds: 10)
                    return count.increment()
                }),
            ])) { results, _ in
                latest = results
                log.append(uqText(results))
            }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "1")
        XCTAssertEqual(log.distinct { $0 }, ["nil", "1"])
        let refetch = latest[0]
        Task { await refetch.refetch() }
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "2")
        // SwiftUI also redraws for the fetchStatus change; the data the view shows changes once.
        XCTAssertEqual(log.distinct { $0 }, ["nil", "1", "2"])
    }

    func test_RQ_useQueries_10_combinesQueries() async {
        let env = SUIEnv()
        let log = RenderLog<UQCombined>()
        let host = await env.mount {
            QueriesProbe(Queries([
                QueryOptions<String>(queryKey: ["c1"], queryFn: { _ in "first result" }),
                QueryOptions<String>(queryKey: ["c2"], queryFn: { _ in "second result" }),
            ], combine: { results in
                UQCombined(res: results.map { $0.data ?? "" }.joined(separator: ","))
            })) { value, _ in log.append(value) }
        }
        await waitUntil(host: host) { log.last?.res == "first result,second result" }
        XCTAssertEqual(log.last, UQCombined(res: "first result,second result"))
    }

    func test_RQ_useQueries_11_doesNotReturnNewValuesWhenCalledWithoutQueries() async {
        let env = SUIEnv()
        let count = Props(0)
        let log = RenderLog<(count: Int, value: [String: String])>()
        let host = await env.mount {
            Driven(props: count) { count in
                QueriesProbe(Queries([QueryOptions<Int>](), combine: { _ in ["empty": "object"] })) { value, _ in
                    log.append((count, value))
                }
            }
        }
        XCTAssertEqual(log.last?.value, ["empty": "object"])
        count.value = 1
        await host.render()
        XCTAssertEqual(log.last?.count, 1)
        XCTAssertEqual(log.distinct { $0.value }.count, 1, "the combined value never changed")
    }

    func test_RQ_useQueries_12_noInfiniteRenderLoopWithEmptyQueries() async {
        let env = SUIEnv()
        let renders = Counter()
        let host = await env.mount {
            QueriesProbe(Queries([QueryOptions<Int>]())) { results, _ in
                XCTAssertTrue(results.isEmpty)
                renders.increment()
            }
        }
        let settled = renders.value
        XCTAssertGreaterThanOrEqual(settled, 1)
        XCTAssertLessThanOrEqual(settled, 2)
        await host.render()
        XCTAssertEqual(renders.value, settled)
    }

    func test_RQ_useQueries_13_callsCombineOnlyWithQueryResults() async {
        let env = SUIEnv()
        let log = RenderLog<String>()
        let host = await env.mount {
            QueriesProbe(Queries([
                sleepingOptions(["q1"], env.clock, delay: 5) { _ in "query1" },
                sleepingOptions(["q2"], env.clock, delay: 20) { _ in "query2" },
            ], combine: { results -> String in
                XCTAssertEqual(results.count, 2)
                return "query1=\(results[0].data ?? "nil"),query2=\(results[1].data ?? "nil")"
            })) { value, _ in log.append(value) }
        }
        await env.advance(21, host: host)
        XCTAssertEqual(log.last, "query1=query1,query2=query2")
    }

    func test_RQ_useQueries_14_combineSeesEveryResultAndUnchangedRefetchKeepsValue() async {
        let env = SUIEnv()
        let count = Box(0)
        let log = RenderLog<String>()
        var refetchAll: (() -> Void)?
        let host = await env.mount {
            QueriesProbe(Queries([
                sleepingOptions(["t1"], env.clock, delay: 5) { _ in "first result \(count.value)" },
                sleepingOptions(["t2"], env.clock, delay: 50) { _ in "second result \(count.value)" },
            ], combine: { results -> String in
                refetchAll = { for result in results { Task { await result.refetch() } } }
                return results.compactMap(\.data).joined(separator: ",")
            })) { value, _ in log.append(value) }
        }
        await env.advance(51, host: host)
        XCTAssertEqual(log.distinct { $0 }, ["", "first result 0", "first result 0,second result 0"])

        count.value = 1
        refetchAll?()
        await host.render()
        await env.advance(51, host: host)
        XCTAssertEqual(log.last, "first result 1,second result 1")
        let distinctBefore = log.distinct { $0 }.count

        refetchAll?()
        await host.render()
        await env.advance(100, host: host)
        // SwiftUI redraws for fetchStatus too; the combined value the view shows does not change.
        XCTAssertEqual(log.distinct { $0 }.count, distinctBefore)
        XCTAssertEqual(log.last, "first result 1,second result 1")
    }

    func test_RQ_useQueries_15_tracksIsLoadingOfEveryObserverInCombine() async {
        let env = SUIEnv()
        let log = RenderLog<String>()
        let host = await env.mount {
            QueriesProbe(Queries([1, 2].map { id in
                sleepingOptions(["post", .int(id)], env.clock, delay: 10) { _ -> String in
                    if id == 2 { throw TestError("FAILURE") }
                    return "Post \(id)"
                }
            }, combine: { results -> Bool in
                _ = results.map(\.data)
                return results.contains { $0.isLoading }
            })) { isLoading, _ in log.append(isLoading ? "Loading..." : "Loaded") }
        }
        XCTAssertEqual(log.last, "Loading...")
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "Loaded")
    }

    func test_RQ_useQueries_16_noStaleClosuresWithCombine() async {
        let env = SUIEnv()
        let count = Props(0)
        let log = RenderLog<String>()
        let host = await env.mount {
            Driven(props: count) { count in
                QueriesProbe(Queries([
                    QueryOptions<String>(queryKey: ["stale"], queryFn: { _ in "result" }),
                ], combine: { results in "\(count) \(results.map { $0.data ?? "" }.joined(separator: ","))" })) { value, _ in
                    log.append(value)
                }
            }
        }
        await waitUntil(host: host) { log.last == "0 result" }
        count.value = 1
        await host.render()
        XCTAssertEqual(log.last, "1 result")
    }

    func test_RQ_useQueries_18_reRunsCombineWhenTheFunctionChanges() async {
        let env = SUIEnv()
        let state = Props(0)
        let calls = Counter()
        let log = RenderLog<String>()
        let host = await env.mount {
            Driven(props: state) { state in
                QueriesProbe(Queries([
                    sleepingOptions(["f1"], env.clock, delay: 10) { _ in "first result" },
                    sleepingOptions(["f2"], env.clock, delay: 20) { _ in "second result" },
                ], combine: { results -> String in
                    calls.increment()
                    return "\(state) " + results.map { $0.data ?? "" }.joined(separator: ",")
                })) { value, _ in log.append(value) }
            }
        }
        await env.advance(21, host: host)
        XCTAssertEqual(log.last, "0 first result,second result")
        let before = calls.value
        state.value = 1
        await host.render()
        XCTAssertGreaterThan(calls.value, before, "a new combine function runs again")
        XCTAssertEqual(log.last, "1 first result,second result")
    }

    func test_RQ_useQueries_20_rendersTheNewCombinedValueOnce() async {
        let env = SUIEnv()
        let log = RenderLog<String>()
        let host = await env.mount {
            QueriesProbe(Queries([
                sleepingOptions(["r1"], env.clock, delay: 10) { _ in "first result" },
                sleepingOptions(["r2"], env.clock, delay: 15) { _ in "second result" },
                sleepingOptions(["r3"], env.clock, delay: 20) { _ in "third result" },
            ], combine: { results in results.contains { $0.isPending } ? "pending" : "foo" })) { value, _ in
                log.append(value)
            }
        }
        XCTAssertEqual(log.last, "pending")
        await env.advance(21, host: host)
        XCTAssertEqual(log.last, "foo")
        XCTAssertEqual(log.distinct { $0 }, ["pending", "foo"])
    }

    func test_RQ_useQueries_21_tracksPropertiesCorrectlyWithCombine() async {
        let env = SUIEnv()
        let log = RenderLog<String>()
        let host = await env.mount {
            QueriesProbe(Queries([
                sleepingOptions(["p1"], env.clock, delay: 10) { _ in "first result" },
                sleepingOptions(["p2"], env.clock, delay: 15) { _ in "second result" },
                sleepingOptions(["p3"], env.clock, delay: 20) { _ in "third result" },
            ], combine: { results -> String in
                if results.contains(where: \.isPending) { return "pending" }
                return results.map { $0.data ?? "" }.joined(separator: ", ")
            })) { value, _ in log.append(value) }
        }
        XCTAssertEqual(log.last, "pending")
        await env.advance(21, host: host)
        XCTAssertEqual(log.last, "first result, second result, third result")
        env.client.setQueryData(["p1"], "first result updated")
        await env.advance(21, host: host)
        XCTAssertEqual(log.last, "first result updated, second result, third result")
    }

    func test_RQ_useQueries_23_noInfiniteRendersWhenRemovingQueries() async {
        let env = SUIEnv()
        let keys = Props<[QueryKey]>([["d1"], ["d2"]])
        let renders = Counter()
        let log = RenderLog<Int>()
        let host = await env.mount {
            Driven(props: keys) { keys in
                QueriesProbe(Queries(keys.map { key in
                    QueryOptions<String>(queryKey: key, queryFn: { _ in "\(key)" })
                })) { results, _ in
                    renders.increment()
                    log.append(results.count)
                }
            }
        }
        await env.advance(0, host: host)
        var before = renders.value
        keys.value = [["d1"]]
        await env.advance(100, host: host)
        XCTAssertLessThan(renders.value - before, 10)
        XCTAssertEqual(log.last, 1)

        before = renders.value
        keys.value = [["d2"]]
        await env.advance(100, host: host)
        XCTAssertLessThan(renders.value - before, 10)
        XCTAssertEqual(log.last, 1)
    }

    func test_RQ_useQueries_24_correctResultsWhenQueryCountChanges() async {
        let env = SUIEnv()
        let n = Props(0)
        let log = RenderLog<(n: Int, length: Int)>()
        let host = await env.mount {
            Driven(props: n) { n in
                QueriesProbe(Queries((0..<n).map { index in
                    QueryOptions<Int>(queryKey: ["count", .int(index)], queryFn: { _ in index })
                })) { results, _ in log.append((n, results.count)) }
            }
        }
        XCTAssertEqual(log.last?.length, 0)
        n.value = 1
        await host.render()
        XCTAssertEqual(log.last?.n, 1)
        XCTAssertEqual(log.last?.length, 1)
        n.value = 2
        await host.render()
        XCTAssertEqual(log.last?.n, 2)
        XCTAssertEqual(log.last?.length, 2)
        for entry in log.values { XCTAssertEqual(entry.length, entry.n) }
    }

    func test_RQ_useQueries_25_noFetchWhileRestoring() async {
        let env = SUIEnv()
        env.client.isRestoring = true
        let calls1 = Counter()
        let calls2 = Counter()
        let log = RenderLog<String>()
        let host = await env.mount {
            QueriesProbe(Queries([
                sleepingOptions(["s1"], env.clock, delay: 10, counter: calls1) { _ in "data1" },
                sleepingOptions(["s2"], env.clock, delay: 10, counter: calls2) { _ in "data2" },
            ])) { results, _ in
                log.append(results.map { "\($0.status)/\($0.fetchStatus)/\($0.data ?? "undefined")" }.joined(separator: " "))
            }
        }
        let idle = "pending/idle/undefined pending/idle/undefined"
        await env.advance(0, host: host)
        XCTAssertEqual(log.last, idle)
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, idle)
        XCTAssertEqual(calls1.value, 0)
        XCTAssertEqual(calls2.value, 0)

        // Native addition: when restoring ends, the mount rule runs.
        env.client.isRestoring = false
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "success/idle/data1 success/idle/data2")
        XCTAssertEqual(calls1.value, 1)
        XCTAssertEqual(calls2.value, 1)
    }

    func test_RQ_useQueries_26_noFetchOfDifferentDurationsWhileRestoring() async {
        let env = SUIEnv()
        env.client.isRestoring = true
        let calls1 = Counter()
        let calls2 = Counter()
        let log = RenderLog<String>()
        let host = await env.mount {
            QueriesProbe(Queries([
                sleepingOptions(["s1"], env.clock, delay: 10, counter: calls1) { _ in "data1" },
                sleepingOptions(["s2"], env.clock, delay: 20, counter: calls2) { _ in "data2" },
            ])) { results, _ in
                log.append(results.map { "\($0.status)/\($0.fetchStatus)/\($0.data ?? "undefined")" }.joined(separator: " "))
            }
        }
        let idle = "pending/idle/undefined pending/idle/undefined"
        for step: Int64 in [0, 11, 10] {
            await env.advance(step, host: host)
            XCTAssertEqual(log.last, idle)
            XCTAssertEqual(calls1.value, 0)
            XCTAssertEqual(calls2.value, 0)
        }
        XCTAssertEqual(log.distinct { $0 }, [idle])
    }
}

import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Checks the test harness itself: each probe view renders, updates and unsubscribes.
@MainActor
final class HarnessSmokeTests: XCTestCase {
    func testMutationProbeRendersStateChanges() async {
        let env = SUIEnv()
        let log = RenderLog<MutationStatus>()
        var observer: MutationObserver<String, String, Void>?
        let clock = env.clock
        let host = await env.mount {
            MutationProbe(MutationOptions<String, String, Void>(mutationKey: ["add"], mutationFn: { v, _ in
                try await clock.sleep(milliseconds: 10); return v
            })) { m in observer = m; log.append(m.status) }
        }
        observer?.mutate("a")
        await host.render()
        let states = RenderLog<[MutationStatus]>()
        let fetching = RenderLog<Int>()
        host.setRoot(VStack {
            MutationProbe(MutationOptions<String, String, Void>(mutationKey: ["add"], mutationFn: { v, _ in v })) { m in observer = m; log.append(m.status) }
            MutationStatesProbe(MutationStates(MutationFilters(mutationKey: ["add"]), select: { $0.status })) { states.append($0) }
            IsMutatingProbe { fetching.append($0) }
        }.queryClient(env.client, wirePlatform: false))
        await host.render()
        XCTAssertEqual(states.last, [.pending])
        XCTAssertEqual(fetching.last, 1)
        await env.advance(10, host: host)
        XCTAssertEqual(states.last, [.success])
        XCTAssertEqual(fetching.last, 0)
        XCTAssertEqual(log.distinct { $0 }, [.idle, .pending, .idle])
    }

    func testQueriesProbeAndPrefetch() async {
        let env = SUIEnv()
        let counter = Counter()
        let log = RenderLog<[String?]>()
        let show = Props(false)
        var options = sleepingOptions(["p"], env.clock, counter: counter) { _ in "p" }
        options.staleTime = .value(.infinite)
        let host = await env.mount {
            Driven(props: show) { show in
                if show {
                    QueriesProbe(Queries([options], combine: { $0.map(\.data) })) { v, _ in log.append(v) }
                }
            }
            .prefetchQuery(options)
        }
        XCTAssertEqual(env.client.isFetching(), 1)
        await env.advance(10, host: host)
        show.value = true
        await host.render()
        XCTAssertEqual(log.last, ["p"])
        XCTAssertEqual(counter.value, 1)
        host.unmount()
        await host.render()
        XCTAssertEqual(env.observerCount(["p"]), 0)
    }
}

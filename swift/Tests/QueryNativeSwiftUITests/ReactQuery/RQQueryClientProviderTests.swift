import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Ports of react-query `QueryClientProvider.test.tsx` (commit 40991b1) to `.queryClient(_:)`.
@MainActor
final class RQQueryClientProviderTests: XCTestCase {
    func test_RQ_QueryClientProvider_1_usesTheProvidedClientsCache() async {
        let env = SUIEnv()
        let log = RenderLog<String?>()
        let host = await env.mount {
            QueryProbe(sleepingOptions(["provider-1"], env.clock) { _ in "test" }) { result, _ in log.append(result.data) }
        }
        await env.advance(10, host: host)
        XCTAssertEqual(log.last, "test")
        XCTAssertEqual(env.client.getQueryData(["provider-1"], as: String.self), "test")
    }

    func test_RQ_QueryClientProvider_2_partitionsCachesPerProvider() async {
        let one = SUIEnv()
        let two = SUIEnv()
        let first = RenderLog<String?>()
        let second = RenderLog<String?>()
        let host = ViewHost(VStack {
            QueryProbe(sleepingOptions(["key1"], one.clock) { _ in "test1" }) { result, _ in first.append(result.data) }
                .queryClient(one.client, wirePlatform: false)
            QueryProbe(sleepingOptions(["key2"], two.clock) { _ in "test2" }) { result, _ in second.append(result.data) }
                .queryClient(two.client, wirePlatform: false)
        })
        await host.render()
        await one.clock.advance(by: 10)
        await two.clock.advance(by: 10)
        await host.render()
        XCTAssertEqual(first.last, "test1")
        XCTAssertEqual(second.last, "test2")
        XCTAssertEqual(one.client.getQueryData(["key1"], as: String.self), "test1")
        XCTAssertNil(one.client.queryCache.find(QueryFilters(queryKey: ["key2"])))
        XCTAssertNil(two.client.queryCache.find(QueryFilters(queryKey: ["key1"])))
        XCTAssertEqual(two.client.getQueryData(["key2"], as: String.self), "test2")
    }

    func test_RQ_QueryClientProvider_3_appliesClientDefaultOptions() async {
        let env = SUIEnv(queries: QueryDefaults(gcTime: .infinite, retry: 0))
        let log = RenderLog<String?>()
        let host = await env.mount {
            QueryProbe(sleepingOptions(["provider-3"], env.clock) { _ in "test" }) { result, _ in log.append(result.data) }
        }
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, "test")
        host.unmount()
        await host.render()
        // The default 5-minute gcTime would have removed it; the client's infinite default keeps it.
        await env.advance(10 * 60_000, host: host)
        XCTAssertEqual(env.client.getQueryData(["provider-3"], as: String.self), "test")
    }
}

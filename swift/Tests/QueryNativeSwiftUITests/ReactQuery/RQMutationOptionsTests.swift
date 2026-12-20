import QueryNative
@testable import QueryNativeSwiftUI
import SwiftUI
import XCTest

/// Holds the latest observer a `MutationProbe` rendered (the test's "button").
@MainActor
private final class MORef {
    var value: MutationObserver<String, Void, Void>?
}

/// Ports of react-query `mutationOptions.test.tsx` (commit 40991b1): one shared `MutationOptions` value
/// used by `@Mutation`, counted by `@IsMutating` and listed by `@MutationStates`.
@MainActor
final class RQMutationOptionsTests: XCTestCase {
    private func options(
        _ key: QueryKey?, _ clock: ManualQueryClock, delay: Int64, data: String
    ) -> MutationOptions<String, Void, Void> {
        MutationOptions<String, Void, Void>(mutationKey: key, mutationFn: { _, _ in
            try await clock.sleep(milliseconds: delay)
            return data
        })
    }

    /// Mounts `@IsMutating(filters)` next to one `@Mutation` per options value, mutates all, and checks the counts.
    private func checkIsMutating(
        _ all: (ManualQueryClock) -> [MutationOptions<String, Void, Void>],
        filters: MutationFilters = MutationFilters(),
        expectedWhileRunning: Int,
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        let env = SUIEnv()
        let list = all(env.clock)
        let refs = list.map { _ in MORef() }
        let log = RenderLog<Int>()
        let host = await env.mount {
            VStack {
                IsMutatingProbe(filters) { log.append($0) }
                ForEach(Array(list.enumerated()), id: \.offset) { index, options in
                    MutationProbe(options) { refs[index].value = $0 }
                }
            }
        }
        XCTAssertEqual(log.last, 0, file: file, line: line)
        refs.forEach { $0.value?.mutate(()) }
        await host.render()
        XCTAssertEqual(log.last, expectedWhileRunning, file: file, line: line)
        await env.advance(51, host: host)
        XCTAssertEqual(log.last, 0, file: file, line: line)
        XCTAssertEqual(log.distinct { $0 }, [0, expectedWhileRunning, 0], file: file, line: line)
    }

    /// Mounts `@MutationStates(filters)` (selecting data) next to one `@Mutation` per options value, mutates all.
    private func checkMutationStates(
        _ all: (ManualQueryClock) -> [MutationOptions<String, Void, Void>],
        filters: MutationFilters,
        expected: [String?],
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        let env = SUIEnv()
        let list = all(env.clock)
        let refs = list.map { _ in MORef() }
        let log = RenderLog<[String?]>()
        let host = await env.mount {
            VStack {
                ForEach(Array(list.enumerated()), id: \.offset) { index, options in
                    MutationProbe(options) { refs[index].value = $0 }
                }
                MutationStatesProbe(MutationStates<String?>(filters, select: { $0.anyState.data as? String })) {
                    log.append($0)
                }
            }
        }
        XCTAssertEqual(log.last, [], file: file, line: line)
        refs.forEach { $0.value?.mutate(()) }
        await host.render()
        await env.advance(11, host: host)
        XCTAssertEqual(log.last, expected, file: file, line: line)
    }

    func test_RQ_mutationOptions_3_useIsMutatingCountsOptionsWithMutationKey() async {
        await checkIsMutating({ [options(["mo-3"], $0, delay: 50, data: "data")] }, expectedWhileRunning: 1)
    }

    func test_RQ_mutationOptions_4_useIsMutatingCountsOptionsWithoutMutationKey() async {
        await checkIsMutating({ [options(nil, $0, delay: 50, data: "data")] }, expectedWhileRunning: 1)
    }

    func test_RQ_mutationOptions_5_useIsMutatingCountsTwoOptionsValues() async {
        await checkIsMutating(
            { [options(["mo-5"], $0, delay: 50, data: "data1"), options(nil, $0, delay: 50, data: "data2")] },
            expectedWhileRunning: 2
        )
    }

    func test_RQ_mutationOptions_6_useIsMutatingFilteredByFirstOptionsKey() async {
        await checkIsMutating(
            { [options(["mo-6"], $0, delay: 50, data: "data1"), options(nil, $0, delay: 50, data: "data2")] },
            filters: MutationFilters(mutationKey: ["mo-6"]),
            expectedWhileRunning: 1
        )
    }

    func test_RQ_mutationOptions_11_useMutationStateListsOptionsWithMutationKey() async {
        await checkMutationStates(
            { [options(["mo-11"], $0, delay: 10, data: "data")] },
            filters: MutationFilters(mutationKey: ["mo-11"], status: .success),
            expected: ["data"]
        )
    }

    func test_RQ_mutationOptions_12_useMutationStateListsOptionsWithoutMutationKey() async {
        await checkMutationStates(
            { [options(nil, $0, delay: 10, data: "data")] },
            filters: MutationFilters(status: .success),
            expected: ["data"]
        )
    }

    func test_RQ_mutationOptions_13_useMutationStateListsTwoOptionsValues() async {
        await checkMutationStates(
            { [options(["mo-13"], $0, delay: 10, data: "data1"), options(nil, $0, delay: 10, data: "data2")] },
            filters: MutationFilters(status: .success),
            expected: ["data1", "data2"]
        )
    }

    func test_RQ_mutationOptions_14_useMutationStateFilteredByFirstOptionsKey() async {
        await checkMutationStates(
            { [options(["mo-14"], $0, delay: 10, data: "data1"), options(nil, $0, delay: 10, data: "data2")] },
            filters: MutationFilters(mutationKey: ["mo-14"], status: .success),
            expected: ["data1"]
        )
    }
}

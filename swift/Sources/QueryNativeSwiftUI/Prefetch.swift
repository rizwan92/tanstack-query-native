import QueryNative
import SwiftUI

extension View {
    /// Starts fetching `options` when this view renders and the query is not in the cache yet
    /// (TanStack `usePrefetchQuery`). Use it on a parent so a child's `@Query` finds the data already loading.
    public func prefetchQuery<T: Sendable>(_ options: QueryOptions<T>) -> some View {
        PrefetchView(trigger: PrefetchTrigger(key: options.queryKey) { client in
            _ = client.queryCache.build(options)
            startPrefetch { await client.prefetchQuery(options) }
        }, content: self)
    }

    /// `prefetchQuery` for an infinite query (TanStack `usePrefetchInfiniteQuery`): loads the first page, or
    /// `pages` pages.
    public func prefetchInfiniteQuery<Page: Sendable, Param: Sendable>(
        _ options: InfiniteQueryOptions<Page, Param>, pages: Int? = nil
    ) -> some View {
        PrefetchView(trigger: PrefetchTrigger(key: options.queryKey) { client in
            _ = client.queryCache.build(options.queryOptions(pages: pages))
            startPrefetch { await client.prefetchInfiniteQuery(options, pages: pages) }
        }, content: self)
    }
}

/// Prefetches on `update()` (before the body of this view and of its children).
@MainActor
struct PrefetchTrigger: @preconcurrency DynamicProperty {
    @Environment(\.queryClient) private var client
    let key: QueryKey
    /// Builds the query at once (so a second render does not prefetch again), then fetches in a task.
    let start: @MainActor (QueryClient) -> Void

    init(key: QueryKey, start: @escaping @MainActor (QueryClient) -> Void) {
        self.key = key
        self.start = start
    }

    mutating func update() {
        let client = requireClient(client)
        guard client.queryCache.find(QueryFilters(queryKey: key, exact: true)) == nil else { return }
        start(client)
    }
}

/// Runs the trigger before its content renders.
private struct PrefetchView<Content: View>: View {
    var trigger: PrefetchTrigger
    let content: Content

    var body: some View {
        content
    }
}

/// Runs `work` at once up to its first suspension where the OS allows it, so the fetch has started before a child
/// view's observer mounts (that observer then joins this fetch instead of starting its own, as `usePrefetchQuery`
/// starts in render). Before iOS/macOS 26 the fetch starts on the next main-actor turn.
@MainActor
private func startPrefetch(_ work: @escaping @MainActor @Sendable () async -> Void) {
    if #available(iOS 26, macOS 26, tvOS 26, watchOS 26, visionOS 26, *) {
        Task.immediate { await work() }
    } else {
        Task { await work() }
    }
}

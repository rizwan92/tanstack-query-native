import Foundation

/// What a streamed query does with its data when it fetches again (W6-03).
public enum StreamRefetchMode: Sendable, Hashable {
    /// Clears the data (back to `initialData`, or none and `pending`) and fills it again chunk by chunk.
    case reset
    /// Keeps the data and adds the new chunks to it.
    case append
    /// Keeps showing the old data and swaps it for the new result when the stream ends.
    case replace
}

/// W6-01/W6-02: a query function that collects a stream. The data is the list of chunks, written to the cache
/// after every chunk; the query stays `fetching` until the stream ends, and an error in the stream is the query
/// error.
///
/// ```swift
/// QueryOptions(queryKey: ["chat", id], queryFn: streamedQuery(streamFn: { _ in api.messages(id) }))
/// ```
///
/// Cancelling the fetch (`cancelQueries`, a refetch that cancels, `cancelOnUnsubscribe`) stops collecting the
/// stream; the data collected so far stays (W6-04).
public func streamedQuery<Stream: AsyncSequence>(
    streamFn: @escaping @Sendable (QueryFunctionContext) async throws -> Stream,
    refetchMode: StreamRefetchMode = .reset
) -> @Sendable (QueryFunctionContext) async throws -> [Stream.Element] where Stream.Element: Sendable, Stream: SendableMetatype, Stream.AsyncIterator: SendableMetatype {
    streamedQuery(
        streamFn: streamFn, refetchMode: refetchMode,
        reducer: { accumulated, chunk in accumulated + [chunk] }, initialValue: []
    )
}

/// W6-02: a streamed query whose data is `reducer(accumulated, chunk)`, starting from `initialValue`.
/// The reducer runs once per chunk; a throwing reducer fails the fetch.
public func streamedQuery<Stream: AsyncSequence, Data: Sendable>(
    streamFn: @escaping @Sendable (QueryFunctionContext) async throws -> Stream,
    refetchMode: StreamRefetchMode = .reset,
    reducer: @escaping @Sendable (Data, Stream.Element) throws -> Data,
    initialValue: Data
) -> @Sendable (QueryFunctionContext) async throws -> Data where Stream.Element: Sendable, Stream: SendableMetatype, Stream.AsyncIterator: SendableMetatype {
    { context in
        let start = try await StreamStart<Data>.begin(context: context, refetchMode: refetchMode)
        let stream = try await streamFn(context)
        // A `replace` refetch collects on the side and only the final result is written (by the fetch).
        let target = start.isRefetch && refetchMode == .replace ? nil : start.query
        var collected = initialValue
        for try await chunk in stream {
            if let query = target {
                let written = try await StreamStart<Data>.write(
                    chunk, into: query, reducer: reducer, initialValue: initialValue
                )
                if !written { break }
            } else {
                if Task.isCancelled { break }
                collected = try reducer(collected, chunk)
            }
        }
        try Task.checkCancellation()
        guard let query = target else { return collected }
        return await StreamStart<Data>.current(query, initialValue: initialValue)
    }
}

/// The cache entry a stream writes into, and whether this fetch is a refetch.
@MainActor
private struct StreamStart<Data: Sendable>: Sendable {
    let query: CachedQuery<Data>?
    let isRefetch: Bool

    static func begin(context: QueryFunctionContext, refetchMode: StreamRefetchMode) throws -> StreamStart {
        // W6-04: no stream starts once the fetch was cancelled (for example during a delay before it).
        try Task.checkCancellation()
        // The fetching query's own hash: a query whose options set `queryKeyHashFn` is found too.
        let query = context.client.queryCache.find(queryHash: context.queryHash) as? CachedQuery<Data>
        // A query with data, or one that failed before, is refetching.
        let isRefetch = query.map { $0.state.data != nil || $0.state.status == .error } ?? false
        if isRefetch, refetchMode == .reset { query?.resetDataForStream() }
        return StreamStart(query: query, isRefetch: isRefetch)
    }

    /// Writes one chunk; false (and no write) once the fetch is cancelled. Checked on the main actor together
    /// with the write, so a chunk that arrives just before cancellation is dropped.
    static func write<Chunk: Sendable>(
        _ chunk: Chunk, into query: CachedQuery<Data>,
        reducer: @Sendable (Data, Chunk) throws -> Data, initialValue: Data
    ) throws -> Bool {
        if Task.isCancelled { return false }
        query.setData(try reducer(query.state.data ?? initialValue, chunk))
        return true
    }

    static func current(_ query: CachedQuery<Data>, initialValue: Data) -> Data {
        query.state.data ?? initialValue
    }
}

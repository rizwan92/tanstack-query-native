package querynative

import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlin.coroutines.cancellation.CancellationException

/** What a refetch of a [streamedQuery] does with the data it already has (W6-03). */
public enum class StreamRefetchMode {
    /** Clear the data (back to `initialData`, or pending without it) and fill it again chunk by chunk. Default. */
    Reset,

    /** Keep the data and add the new chunks to it. */
    Append,

    /** Keep showing the old data; swap it for the new result when the stream ends. */
    Replace,
}

/**
 * W6-01, W6-02: a query function from a stream. Every chunk is added to a list, and the list is written to the
 * cache after every chunk; the query stays fetching until the stream ends, and an error in the stream is the query
 * error. Cancelling the fetch stops collecting; the data collected so far stays (W6-04).
 *
 * ```
 * QueryOptions(queryKeyOf("chat", id), queryFn = streamedQuery { api.messages(id) })
 * ```
 */
public fun <TChunk> streamedQuery(
    refetchMode: StreamRefetchMode = StreamRefetchMode.Reset,
    streamFn: suspend (QueryFunctionContext) -> Flow<TChunk>,
): suspend (QueryFunctionContext) -> List<TChunk> =
    streamedQuery(refetchMode, emptyList(), { acc, chunk -> ArrayList<TChunk>(acc.size + 1).apply { addAll(acc); add(chunk) } }, streamFn)

/**
 * W6-02: like [streamedQuery], but the data is `reducer(acc, chunk)` folded from [initialValue] (the first chunk of
 * a fetch is reduced onto the cached data, or onto [initialValue] when there is none). The reducer runs under the
 * query's lock so each chunk's read and write are atomic: keep it fast and do not write to the same query from it.
 *
 * ```
 * QueryOptions(queryKeyOf("total"), queryFn = streamedQuery(initialValue = 0, reducer = { sum, n: Int -> sum + n }) { numbers() })
 * ```
 */
public fun <TChunk, TData : Any> streamedQuery(
    refetchMode: StreamRefetchMode = StreamRefetchMode.Reset,
    initialValue: TData,
    reducer: (acc: TData, chunk: TChunk) -> TData,
    streamFn: suspend (QueryFunctionContext) -> Flow<TChunk>,
): suspend (QueryFunctionContext) -> TData = { context ->
    @Suppress("UNCHECKED_CAST")
    val query = context.fetchScratch.owner as Query<TData>?
    if (query == null) {
        // Called outside a query fetch: nothing to write to, so only fold the stream.
        var acc = initialValue
        streamFn(context).collect { acc = reducer(acc, it) }
        acc
    } else {
        StreamRun(query, context, refetchMode, initialValue, reducer).run(streamFn)
    }
}

/** One fetch of a streamed query that writes to [query] while its fetch is the current one. */
private class StreamRun<TChunk, TData : Any>(
    private val query: Query<TData>,
    private val context: QueryFunctionContext,
    private val refetchMode: StreamRefetchMode,
    private val initialValue: TData,
    private val reducer: (TData, TChunk) -> TData,
) {
    private val scratch = context.fetchScratch

    suspend fun run(streamFn: suspend (QueryFunctionContext) -> Flow<TChunk>): TData {
        val isRefetch = query.state.value.data != null
        if (isRefetch && refetchMode == StreamRefetchMode.Reset) reset()
        val stream = streamFn(context)
        if (isRefetch && refetchMode == StreamRefetchMode.Replace) {
            // The old data stays until the stream ends; the fetch then writes the new result.
            var acc = initialValue
            stream.collect { acc = reducer(acc, it) }
            currentCoroutineContext().ensureActive()
            return acc
        }
        var last: TData? = null
        stream.collect { chunk -> last = write(chunk) }
        return last ?: query.state.value.data ?: initialValue
    }

    /** W6-03 reset: back to the query's initial state (its `initialData`, or pending), still fetching. */
    private fun reset() {
        val initial = query.options.initialDataValue()
        ensureCurrent(
            query.updateIfCurrent(scratch, QueryAction.SetState) {
                it.copy(data = initial, error = null, status = if (initial != null) QueryStatus.Success else QueryStatus.Pending)
            },
        )
    }

    /**
     * Folds [chunk] onto the cached data and writes it, as `setQueryData` does; returns the new data. The read, the
     * reducer and the write are one step under the query lock, so a `setQueryData` from another thread lands either
     * before (and the chunk is reduced onto it) or after, never in between and lost. The reducer should be fast.
     */
    private suspend fun write(chunk: TChunk): TData {
        currentCoroutineContext().ensureActive()
        val now = context.client.clock.now()
        var next: TData? = null
        ensureCurrent(
            query.updateIfCurrent(scratch, QueryAction.Success) {
                val reduced = reducer(it.data ?: initialValue, chunk)
                next = reduced
                it.copy(
                    data = reduced,
                    dataUpdatedAt = now,
                    dataUpdateCount = it.dataUpdateCount + 1,
                    error = null,
                    status = QueryStatus.Success,
                    isInvalidated = false,
                )
            },
        )
        return checkNotNull(next)
    }

    /** W6-04: a cancelled or replaced fetch stops collecting its stream. */
    private fun ensureCurrent(written: Boolean) {
        if (!written) throw CancellationException("The fetch of ${query.queryKey} is no longer current; its stream stops")
    }
}

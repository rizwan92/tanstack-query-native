package querynative

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertSame

/**
 * Ports of TanStack `streamedQuery.test.tsx` (rows in `conformance/tanstack/streamedQuery.md`). The stream is a
 * Kotlin [Flow]; "consumes the signal" maps to `cancelOnUnsubscribe = true` (D20).
 */
@OptIn(ExperimentalCoroutinesApi::class)
class TqStreamedQueryTest {

    private val key = queryKeyOf("stream")

    /** `createAsyncNumberGenerator`: [amount] numbers from [start], one every 50 ms. */
    private fun numbers(amount: Int, start: Int = 0): Flow<Int> = flow {
        for (n in start until start + amount) {
            delay(50)
            emit(n)
        }
    }

    private fun assertResult(
        result: QueryResult<*>,
        status: QueryStatus,
        fetchStatus: FetchStatus,
        data: Any?,
        error: Throwable? = null,
    ) {
        assertEquals(status, result.status, "status")
        assertEquals(fetchStatus, result.fetchStatus, "fetchStatus")
        assertEquals(data, result.data, "data")
        assertSame(error, result.error, "error")
    }

    private fun assertState(state: QueryState<*>?, status: QueryStatus, fetchStatus: FetchStatus, data: Any?) {
        assertEquals(status, state?.status, "status")
        assertEquals(fetchStatus, state?.fetchStatus, "fetchStatus")
        assertEquals(data, state?.data, "data")
    }

    @Test
    fun TQ_streamedQuery_1_streamsDataFromAFlow() = runTest {
        val observer = QueryObserver(testClient(), QueryOptions(key, queryFn = streamedQuery { numbers(3) }))
        observer.subscribe()
        assertResult(observer.getCurrentResult(), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(50)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(0))
        advance(50)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(0, 1))
        advance(50)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, listOf(0, 1, 2))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_2_listChunksAreKeptAsItems() = runTest {
        val observer = QueryObserver(
            testClient(),
            QueryOptions(key, queryFn = streamedQuery { flow { numbers(3).collect { emit(listOf(it, it)) } } }),
        )
        observer.subscribe()
        assertResult(observer.getCurrentResult(), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(50)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(listOf(0, 0)))
        advance(50)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(listOf(0, 0), listOf(1, 1)))
        advance(50)
        assertResult(
            observer.getCurrentResult(),
            QueryStatus.Success,
            FetchStatus.Idle,
            listOf(listOf(0, 0), listOf(1, 1), listOf(2, 2)),
        )
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_3_emptyStreamEndsWithAnEmptyList() = runTest {
        val observer = QueryObserver(testClient(), QueryOptions(key, queryFn = streamedQuery { flowOf<Int>() }))
        observer.subscribe()
        assertResult(observer.getCurrentResult(), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(50)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, emptyList<Int>())
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_4_resetIsTheDefaultOnRefetch() = runTest {
        val observer = QueryObserver(testClient(), QueryOptions(key, queryFn = streamedQuery { numbers(2) }))
        observer.subscribe()
        assertResult(observer.getCurrentResult(), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(100)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, listOf(0, 1))

        observer.refetch()
        advance(10)
        assertResult(observer.getCurrentResult(), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(40)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(0))
        advance(50)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, listOf(0, 1))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_5_appendKeepsOldDataAndAddsChunks() = runTest {
        val observer = QueryObserver(
            testClient(),
            QueryOptions(key, queryFn = streamedQuery(StreamRefetchMode.Append) { numbers(2) }),
        )
        observer.subscribe()
        assertResult(observer.getCurrentResult(), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(100)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, listOf(0, 1))

        observer.refetch()
        advance(10)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(0, 1))
        advance(40)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(0, 1, 0))
        advance(50)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, listOf(0, 1, 0, 1))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_6_replaceKeepsOldDataUntilTheStreamEnds() = runTest {
        var offset = 0
        val observer = QueryObserver(
            testClient(),
            QueryOptions(key, queryFn = streamedQuery(StreamRefetchMode.Replace) { numbers(2, offset) }),
        )
        observer.subscribe()
        assertResult(observer.getCurrentResult(), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(100)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, listOf(0, 1))

        offset = 100
        observer.refetch()
        advance(10)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(0, 1))
        advance(40)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(0, 1))
        advance(50)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, listOf(100, 101))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_7_refetchCancelsTheRunningStream() = runTest {
        val observer = QueryObserver(
            testClient(),
            QueryOptions(key, queryFn = streamedQuery(StreamRefetchMode.Append) { numbers(3) }),
        )
        observer.subscribe()
        assertResult(observer.getCurrentResult(), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(100)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(0, 1))

        observer.refetch()
        advance(10)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(0, 1))
        advance(40)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf(0, 1, 0))
        advance(100)
        // The first stream's last chunk (2) never arrives: it was cancelled at 100 ms.
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, listOf(0, 1, 0, 1, 2))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_8_cancelOnUnsubscribeStopsTheStream() = runTest {
        val client = testClient()
        val observer = QueryObserver(
            client,
            QueryOptions(key, cancelOnUnsubscribe = true, queryFn = streamedQuery { numbers(3) }),
        )
        observer.subscribe()
        assertState(client.queryState(key), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(60)
        assertState(client.queryState(key), QueryStatus.Success, FetchStatus.Fetching, listOf(0))

        observer.unsubscribe()
        advance(10)
        assertState(client.queryState(key), QueryStatus.Success, FetchStatus.Idle, listOf(0))
        advance(100)
        assertState(client.queryState(key), QueryStatus.Success, FetchStatus.Idle, listOf(0))
    }

    @Test
    fun TQ_streamedQuery_9_streamContinuesAfterUnsubscribeByDefault() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions(key, queryFn = streamedQuery { numbers(3) }))
        observer.subscribe()
        assertState(client.queryState(key), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(60)
        assertState(client.queryState(key), QueryStatus.Success, FetchStatus.Fetching, listOf(0))

        observer.unsubscribe()
        advance(50)
        assertState(client.queryState(key), QueryStatus.Success, FetchStatus.Fetching, listOf(0, 1))
    }

    /** #10 runs with and without a pass-through `persister` (TanStack `(queryFn, context) => queryFn({ ...context })`). */
    private fun TQ_streamedQuery_10(mode: StreamRefetchMode, expected: List<Int>, passThrough: Boolean = false) = runTest {
        val client = testClient()
        client.setQueryData<List<Int>>(key) { listOf(99) }
        val persister: QueryPersister<List<Int>>? = if (passThrough) { fn, context, _ -> fn(context) } else null
        val observer = QueryObserver(client, QueryOptions(key, persister = persister, queryFn = streamedQuery(mode) { numbers(3) }))
        observer.subscribe()
        advance(50)
        client.cancelQueries(key)
        assertEquals(expected, client.queryData(key))
        advance(150)
        assertEquals(expected, client.queryData(key))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_10a_cancelStopsAppendWrites() = TQ_streamedQuery_10(StreamRefetchMode.Append, listOf(99, 0))

    @Test
    fun TQ_streamedQuery_10b_cancelStopsReplaceWrites() = TQ_streamedQuery_10(StreamRefetchMode.Replace, listOf(99))

    @Test
    fun TQ_streamedQuery_10c_cancelStopsAppendWritesThroughAPersister() =
        TQ_streamedQuery_10(StreamRefetchMode.Append, listOf(99, 0), passThrough = true)

    @Test
    fun TQ_streamedQuery_10d_cancelStopsReplaceWritesThroughAPersister() =
        TQ_streamedQuery_10(StreamRefetchMode.Replace, listOf(99), passThrough = true)

    @Test
    fun TQ_streamedQuery_11_nonStreamedReplacementSurvivesTheOldStream() = runTest {
        val client = testClient()
        val streamed = streamedQuery { numbers(3) }
        val observer = QueryObserver(client, QueryOptions(key) { streamed(it) })
        observer.subscribe()
        advance(50)
        observer.setOptions(QueryOptions(key) { listOf(100) })
        observer.refetchAsync()
        advance(150)
        assertEquals(listOf(100), client.queryData(key))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_12_newStreamSurvivesTheOldStream() = runTest {
        val client = testClient()
        var offset = 0
        val observer = QueryObserver(
            client,
            QueryOptions(key, queryFn = streamedQuery { numbers(3, offset).also { offset += 100 } }),
        )
        observer.subscribe()
        advance(50)
        observer.refetch()
        advance(150)
        assertEquals(listOf(100, 101, 102), client.queryData(key))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_13_chunkQueuedJustBeforeCancelIsIgnored() = runTest {
        val client = testClient()
        client.setQueryData<List<Int>>(key) { listOf(99) }
        val chunk = CompletableDeferred<Int>()
        var nextCalls = 0
        val observer = QueryObserver(
            client,
            QueryOptions(
                key,
                queryFn = streamedQuery(StreamRefetchMode.Append) {
                    flow {
                        nextCalls++
                        emit(chunk.await())
                    }
                },
            ),
        )
        observer.subscribe()
        runCurrent()
        chunk.complete(1)
        client.cancelQueries(key)
        runCurrent()
        assertEquals(listOf(99), client.queryData(key))
        assertEquals(1, nextCalls)
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_14_noStreamStartsAfterCancelDuringADelayedQueryFn() = runTest {
        val client = testClient()
        client.setQueryData<List<Int>>(key) { listOf(99) }
        var streamCalls = 0
        val streamed = streamedQuery {
            streamCalls++
            numbers(1)
        }
        val observer = QueryObserver(
            client,
            QueryOptions(key) {
                delay(50)
                streamed(it)
            },
        )
        observer.subscribe()
        client.cancelQueries(key)
        client.setQueryData<List<Int>>(key) { listOf(100) }
        advance(100)
        assertEquals(0, streamCalls)
        assertEquals(listOf(100), client.queryData(key))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_14b_noStreamStartsAfterCancelDuringADelayedPersister() = runTest {
        val client = testClient()
        client.setQueryData<List<Int>>(key) { listOf(99) }
        var streamCalls = 0
        val observer = QueryObserver(
            client,
            QueryOptions(
                key,
                persister = { fn, context, _ ->
                    delay(50)
                    fn(context)
                },
                queryFn = streamedQuery {
                    streamCalls++
                    numbers(1)
                },
            ),
        )
        observer.subscribe()
        client.cancelQueries(key)
        client.setQueryData<List<Int>>(key) { listOf(100) }
        advance(100)
        assertEquals(0, streamCalls)
        assertEquals(listOf(100), client.queryData(key))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_16_customReducer() = runTest {
        val observer = QueryObserver(
            testClient(),
            QueryOptions(
                key,
                queryFn = streamedQuery(initialValue = emptyMap(), reducer = { acc: Map<Int, Boolean>, chunk: Int -> acc + (chunk to true) }) {
                    numbers(2)
                },
            ),
        )
        observer.subscribe()
        assertResult(observer.getCurrentResult(), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(100)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, mapOf(0 to true, 1 to true))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_17_customReducerWithInitialValue() = runTest {
        val observer = QueryObserver(
            testClient(),
            QueryOptions(
                key,
                queryFn = streamedQuery(
                    initialValue = mapOf(10 to true, 11 to true),
                    reducer = { acc: Map<Int, Boolean>, chunk: Int -> acc + (chunk to true) },
                ) { numbers(2) },
            ),
        )
        observer.subscribe()
        assertResult(observer.getCurrentResult(), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(100)
        assertResult(
            observer.getCurrentResult(),
            QueryStatus.Success,
            FetchStatus.Idle,
            mapOf(10 to true, 11 to true, 0 to true, 1 to true),
        )
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_19_resetRefetchErrorKeepsInitialData() = runTest {
        var shouldError = false
        val error = Boom("stream failed")
        val observer = QueryObserver(
            testClient(),
            QueryOptions(
                key,
                initialData = listOf<Any>("initial"),
                retry = RetryPolicy.Never,
                queryFn = streamedQuery(StreamRefetchMode.Reset) {
                    flow<Any> {
                        if (shouldError) throw error
                        emit(0)
                    }
                },
            ),
        )
        observer.subscribe()
        runCurrent()
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, listOf("initial", 0))

        shouldError = true
        val refetched = observer.refetchAsync()
        assertEquals(QueryStatus.Error, refetched.status)
        assertSame(error, refetched.error)
        assertEquals(listOf<Any>("initial"), refetched.data)
        assertResult(observer.getCurrentResult(), QueryStatus.Error, FetchStatus.Idle, listOf<Any>("initial"), error)
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_20_fetchAfterAnInitialErrorResetsInResetMode() = runTest {
        var shouldError = true
        val error = Boom("stream failed")
        val observer = QueryObserver(
            testClient(),
            QueryOptions(
                key,
                retry = RetryPolicy.Never,
                queryFn = streamedQuery(StreamRefetchMode.Reset) {
                    flow {
                        if (shouldError) throw error
                        emitAll(numbers(1))
                    }
                },
            ),
        )
        observer.subscribe()
        runCurrent()
        assertResult(observer.getCurrentResult(), QueryStatus.Error, FetchStatus.Idle, null, error)

        shouldError = false
        observer.refetch()
        runCurrent()
        assertResult(observer.getCurrentResult(), QueryStatus.Pending, FetchStatus.Fetching, null)
        advance(50)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, listOf(0))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_21_resetGoesBackToInitialDataAfterAnInitialError() = runTest {
        var shouldError = true
        val error = Boom("stream failed")
        val observer = QueryObserver(
            testClient(),
            QueryOptions(
                key,
                initialData = listOf<Any>("initial"),
                retry = RetryPolicy.Never,
                queryFn = streamedQuery(StreamRefetchMode.Reset) {
                    flow<Any> {
                        if (shouldError) throw error
                        emitAll(numbers(1))
                    }
                },
            ),
        )
        observer.subscribe()
        runCurrent()
        assertResult(observer.getCurrentResult(), QueryStatus.Error, FetchStatus.Idle, listOf<Any>("initial"), error)

        shouldError = false
        observer.refetch()
        runCurrent()
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Fetching, listOf<Any>("initial"))
        advance(50)
        assertResult(observer.getCurrentResult(), QueryStatus.Success, FetchStatus.Idle, listOf("initial", 0))
        observer.unsubscribe()
    }

    @Test
    fun TQ_streamedQuery_22_replaceCallsTheReducerOncePerChunk() = runTest {
        val seen = mutableListOf<Int>()
        val observer = QueryObserver(
            testClient(),
            QueryOptions(
                key,
                queryFn = streamedQuery(
                    refetchMode = StreamRefetchMode.Replace,
                    initialValue = emptyList(),
                    reducer = { acc: List<Int>, chunk: Int ->
                        seen += chunk
                        acc + chunk
                    },
                ) { flowOf(1, 2, 3) },
            ),
        )
        observer.subscribe()
        runCurrent()
        assertEquals(listOf(1, 2, 3), seen)
        assertEquals(listOf(1, 2, 3), observer.getCurrentResult().data)

        observer.refetch()
        runCurrent()
        assertEquals(listOf(1, 2, 3, 1, 2, 3), seen)
        assertEquals(listOf(1, 2, 3), observer.getCurrentResult().data)
        observer.unsubscribe()
    }
}

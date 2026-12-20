package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.onCompletion
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlin.coroutines.cancellation.CancellationException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

/** One test per SPEC §16 item (W6-01…W6-04). */
@OptIn(ExperimentalCoroutinesApi::class)
class Wave6Test {

    private val key = queryKeyOf("w6")

    /** [amount] numbers from [start], one every 50 ms; [ended] records how the stream ended. */
    private fun numbers(amount: Int, start: Int = 0, ended: MutableList<Throwable?>? = null): Flow<Int> = flow {
        for (n in start until start + amount) {
            delay(50)
            emit(n)
        }
    }.onCompletion { ended?.add(it) }

    @Test
    fun W6_01_dataPerChunkFetchingUntilTheEndAndStreamErrorIsQueryError() = runTest {
        val client = testClient()
        val observer = QueryObserver(
            client,
            QueryOptions(
                key,
                retry = RetryPolicy.Never,
                queryFn = streamedQuery {
                    flow {
                        emitAll(numbers(2))
                        delay(50)
                        throw Boom("stream broke")
                    }
                },
            ),
        )
        observer.subscribe()
        advance(50)
        observer.getCurrentResult().let {
            assertEquals(listOf(0), it.data)
            assertEquals(QueryStatus.Success, it.status)
            assertEquals(FetchStatus.Fetching, it.fetchStatus)
        }
        advance(50)
        assertEquals(listOf(0, 1), observer.getCurrentResult().data)
        assertEquals(FetchStatus.Fetching, observer.getCurrentResult().fetchStatus)
        advance(50)
        observer.getCurrentResult().let {
            assertEquals(QueryStatus.Error, it.status)
            assertEquals(FetchStatus.Idle, it.fetchStatus)
            assertEquals("stream broke", it.error?.message)
            assertEquals(listOf(0, 1), it.data) // chunks written before the error stay
        }
        // Each chunk is a data update, and so is the end of the stream.
        assertEquals(2, client.queryState(key)?.dataUpdateCount)
        observer.unsubscribe()
    }

    @Test
    fun W6_02_defaultListOrReducedValue() = runTest {
        val client = testClient()
        assertEquals(listOf("a", "b"), client.fetchQuery(QueryOptions(key, queryFn = streamedQuery { flowOf("a", "b") })))
        val total = client.fetchQuery(
            QueryOptions(
                queryKeyOf("w6", "sum"),
                queryFn = streamedQuery(initialValue = 10, reducer = { sum: Int, n: Int -> sum + n }) { flowOf(1, 2, 3) },
            ),
        )
        assertEquals(16, total)
        assertEquals(16, client.queryData(queryKeyOf("w6", "sum")))
    }

    @Test
    fun W6_03_refetchModes() = runTest {
        val client = testClient()
        val seen = mutableMapOf<StreamRefetchMode, MutableList<Any?>>()
        for (mode in StreamRefetchMode.entries) {
            var start = 0
            val k = queryKeyOf("w6", mode.name)
            val observer = QueryObserver(client, QueryOptions(k, queryFn = streamedQuery(mode) { numbers(2, start) }))
            observer.subscribe()
            advance(100)
            start = 10
            observer.refetch()
            runCurrent()
            val log = seen.getOrPut(mode) { mutableListOf() }
            log += observer.getCurrentResult().data // just after the refetch starts
            advance(50)
            log += observer.getCurrentResult().data // after the first new chunk
            advance(50)
            log += observer.getCurrentResult().data // stream ended
            observer.unsubscribe()
        }
        assertEquals<Any?>(listOf(null, listOf(10), listOf(10, 11)), seen[StreamRefetchMode.Reset])
        assertEquals<Any?>(listOf(listOf(0, 1), listOf(0, 1, 10), listOf(0, 1, 10, 11)), seen[StreamRefetchMode.Append])
        assertEquals<Any?>(listOf(listOf(0, 1), listOf(0, 1), listOf(10, 11)), seen[StreamRefetchMode.Replace])
    }

    @Test
    fun W6_04_cancelStopsTheStreamAndKeepsCollectedData() = runTest {
        val client = testClient()
        val ended = mutableListOf<Throwable?>()
        val observer = QueryObserver(client, QueryOptions(key, queryFn = streamedQuery { numbers(3, ended = ended) }))
        observer.subscribe()
        advance(50)
        client.cancelQueries(key)
        runCurrent()
        val state = client.queryState(key)
        assertEquals(listOf(0), state?.data)
        assertEquals(QueryStatus.Success, state?.status)
        assertEquals(FetchStatus.Idle, state?.fetchStatus)
        assertIs<CancellationException>(ended.single()) // the stream itself was stopped
        advance(200)
        assertEquals(listOf(0), client.queryData(key))
        observer.unsubscribe()

        // D20: with cancelOnUnsubscribe, leaving the screen stops the stream; without it the stream runs on.
        val leaving = mutableListOf<Throwable?>()
        val k = queryKeyOf("w6", "leave")
        val screen = QueryObserver(client, QueryOptions(k, cancelOnUnsubscribe = true, queryFn = streamedQuery { numbers(3, ended = leaving) }))
        screen.subscribe()
        advance(50)
        screen.unsubscribe()
        runCurrent()
        assertIs<CancellationException>(leaving.single())
        assertEquals(listOf(0), client.queryData(k))
        assertEquals(FetchStatus.Idle, client.queryState(k)?.fetchStatus)

        val staying = mutableListOf<Throwable?>()
        val k2 = queryKeyOf("w6", "stay")
        val other = QueryObserver(client, QueryOptions(k2, queryFn = streamedQuery { numbers(3, ended = staying) }))
        other.subscribe()
        advance(50)
        other.unsubscribe()
        advance(100)
        assertEquals(listOf(0, 1, 2), client.queryData(k2))
        assertTrue(staying.single() == null) // ended normally
    }

    @Test
    fun W6_02_reducerReadAndWriteAreAtomicAgainstSetQueryDataFromAnotherThread() = runTest {
        val client = testClient()
        val setterStarted = CountDownLatch(1)
        var setter: Thread? = null
        val reducer = { acc: List<Int>, chunk: Int ->
            if (chunk == 0) {
                // Another thread writes while this chunk is being reduced. Before the fix it landed between the
                // reducer's read and the chunk's write, and the chunk's write then overwrote it.
                setter = thread {
                    setterStarted.countDown()
                    client.setQueryData<List<Int>>(key) { listOf(500) }
                }
                setterStarted.await(1, TimeUnit.SECONDS)
                Thread.sleep(100)
            }
            acc + chunk
        }
        val observer = QueryObserver(
            client,
            QueryOptions(
                key,
                queryFn = streamedQuery(initialValue = emptyList(), reducer = reducer) {
                    flow {
                        emit(0)
                        setter!!.join()
                        emit(1)
                    }
                },
            ),
        )
        observer.subscribe()
        runCurrent()
        // The other thread's write waited for the chunk write, then won; the next chunk is reduced onto it.
        assertEquals(listOf(500, 1), client.queryData(key))
        observer.unsubscribe()
    }
}

package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.coroutines.cancellation.CancellationException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

/** SPEC §10 settled details (D-numbers) that the B tests do not already cover. */
@OptIn(ExperimentalCoroutinesApi::class)
class SettledDetailsTest {

    private val key = queryKeyOf("k")

    @Test
    fun D05_throwingPerCallHookIsIgnored() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, Unit> { v -> v })
        observer.mutate("a", onSuccess = { _, _, _ -> throw Boom("hook") }, onSettled = { _, _, _, _ -> throw Boom("hook") })
        runCurrent()
        assertTrue(observer.state.value.isSuccess)
        observer.mutate("b", onError = { _, _, _ -> throw Boom("hook") })
        runCurrent()
        assertEquals("b", observer.state.value.data)
    }

    @Test
    fun D07_garbageCollectionWaitsForARunningFetch() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions(key, gcTime = 1.seconds) { FakeApi(latency = 5000).get() })
        observer.subscribe()
        runCurrent()
        observer.unsubscribe()
        advance(1000)
        assertEquals(1, client.findQueries().size)
        advance(4000)
        assertEquals("v1", client.getQueryData<String>(key))
        advance(1000)
        assertTrue(client.findQueries().isEmpty())
    }

    @Test
    fun D08_clientFollowsManagersFromCreationAndMountIsIdempotent() = runTest {
        val focus = FocusManager()
        val client = testClient(focus = focus)
        val api = FakeApi(latency = 0)
        QueryObserver(client, QueryOptions(key) { api.get() }).subscribe()
        runCurrent()

        fun refocus(): Int {
            advance(1)
            focus.setFocused(false)
            focus.setFocused(true)
            runCurrent()
            return api.calls
        }
        assertEquals(2, refocus()) // no mount() call needed
        client.unmount()
        assertEquals(2, refocus())
        client.mount()
        client.mount()
        client.unmount() // not counted: one unmount stops
        assertEquals(2, refocus())
        client.mount()
        assertEquals(3, refocus())
    }

    @Test
    fun D09_missingQueryFunctionIsAQueryError() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions<String>(key))
        observer.subscribe()
        runCurrent()
        with(observer.result.value) {
            assertEquals(QueryStatus.Error, status)
            assertTrue(error is MissingQueryFunctionException)
            assertEquals(1, failureCount) // not retried
        }
    }

    @Test
    fun D11_initialDataFillsAnyQueryWithoutData() = runTest {
        val client = testClient()
        QueryObserver(client, QueryOptions<String>(key, retry = RetryPolicy.Never) { throw Boom() }).subscribe()
        runCurrent()
        assertEquals(QueryStatus.Error, client.getQueryState<String>(key)!!.status)

        val observer = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Infinite, initialData = "init") { "fetched" })
        observer.subscribe()
        assertEquals("init", observer.result.value.data)
        assertEquals(QueryStatus.Success, observer.result.value.status)
    }

    @Test
    fun D13_imperativeFetchesDoNotRetryByDefault() = runTest {
        var calls = 0
        val failing: suspend (QueryFunctionContext) -> String = { calls++; throw Boom() }
        val client = testClient()

        assertFailsWith<Boom> { client.fetchQuery(QueryOptions(key, queryFn = failing)) }
        assertEquals(1, calls)
        client.prefetchQuery(QueryOptions(queryKeyOf("p"), queryFn = failing))
        assertEquals(2, calls)
        assertFailsWith<Boom> { client.ensureQueryData(QueryOptions(queryKeyOf("e"), queryFn = failing)) }
        assertEquals(3, calls)

        calls = 0
        val zeroDelay = RetryDelay.fixed(Duration.ZERO)
        assertFailsWith<Boom> {
            client.fetchQuery(QueryOptions(key, retry = RetryPolicy.times(1), retryDelay = zeroDelay, queryFn = failing))
        }
        assertEquals(2, calls)

        calls = 0
        client.setQueryDefaults(queryKeyOf("d"), QueryDefaults(retry = RetryPolicy.times(2), retryDelay = zeroDelay))
        assertFailsWith<Boom> { client.fetchQuery(QueryOptions(queryKeyOf("d", 1), queryFn = failing)) }
        assertEquals(3, calls)
    }

    @Test
    fun D14_waitersGetTheReplacingFetchOrACancellationError() = runTest {
        val client = testClient()
        val api = FakeApi()
        val observer = QueryObserver(client, QueryOptions(key) { api.get() })
        observer.subscribe()
        val waiter = async { client.fetchQuery(QueryOptions(key) { api.get() }) }
        advance(50)
        observer.refetch() // replaces the running fetch
        advance(100)
        assertEquals("v2", waiter.await())

        val cancelled = async {
            try {
                client.fetchQuery(QueryOptions(queryKeyOf("slow")) { delay(100); "late" })
            } catch (_: CancellationException) {
                "cancelled"
            }
        }
        advance(50)
        client.cancelQueries(queryKeyOf("slow"))
        runCurrent()
        assertEquals("cancelled", cancelled.await())
    }

    @Test
    fun D15_typedReadersReturnNullOnATypeMismatch() = runTest {
        val client = testClient()
        client.setQueryData<String>(key) { "text" }
        assertEquals("text", client.getQueryData<String>(key))
        assertNull(client.getQueryData<Int>(key))
        assertEquals("text", client.getQueryState<String>(key)?.data)
        assertNull(client.getQueryState<Int>(key))
        assertEquals("text", client.queryData(key))
        assertEquals("text", client.queryState(key)?.data)

        // The updater sees no data when the cached data is of another type.
        var seen: Int? = -1
        assertNull(client.setQueryData<Int>(key) { old -> seen = old; null })
        assertNull(seen)
        assertEquals("text", client.getQueryData<String>(key))

        assertEquals("fresh", client.ensureQueryData(QueryOptions(queryKeyOf("other")) { "fresh" }))
    }
}

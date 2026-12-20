package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/** Ports of TanStack `queryObserver.test.tsx` (commit 40991b1). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqQueryObserverTest {

    private val key = queryKeyOf("observer")

    private data class Count(val count: Int)

    private data class MyCount(val myCount: Int)

    /** Consecutive duplicates removed: TanStack batches intermediate notifications that we emit separately. */
    private fun <T> List<T>.squashed(): List<T> = fold(mutableListOf()) { acc, x -> if (acc.lastOrNull() != x) acc += x; acc }

    @Test
    fun TQ_queryObserver_3_instantQueryFnStillGoesThroughPending() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions(key) { "data" })
        observer.subscribe()
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertEquals(FetchStatus.Fetching, fetchStatus)
            assertNull(data)
        }
        runCurrent()
        with(observer.result.value) {
            assertEquals(QueryStatus.Success, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
            assertEquals("data", data)
        }
    }

    @Test
    fun TQ_queryObserver_4_disabledObserverReadsLatestData() = runTest {
        val client = testClient()
        client.setQueryData<String>(key) { "data" }
        val observer = QueryObserver(client, QueryOptions<String>(key, enabled = false))
        observer.subscribe()
        assertEquals(QueryStatus.Success, observer.result.value.status)
        assertEquals("data", observer.result.value.data)
    }

    @Test
    fun TQ_queryObserver_6_disabledQueryIsNotRefetchedByInvalidateAll() = runTest {
        val client = testClient()
        var count = 0
        val observer = QueryObserver(client, QueryOptions(key, staleTime = Duration.INFINITE, enabled = false) { delay(10); count++; "data" })
        observer.subscribe()
        launch { client.invalidateQueries(QueryFilters(queryKey = key), refetchType = RefetchType.All) }
        runCurrent()
        assertEquals(0, count)
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
        }
        advance(10)
        assertEquals(0, count)
    }

    @Test
    fun TQ_queryObserver_8_enabledWhileUnsubscribedFetchesOnResubscribe() = runTest {
        val client = testClient()
        var count = 0
        val options = QueryOptions(key, staleTime = Duration.INFINITE, enabled = false) { delay(10); count++; "data" }
        val observer = QueryObserver(client, options)
        observer.subscribe()
        assertEquals(FetchStatus.Idle, observer.result.value.fetchStatus)
        observer.unsubscribe()
        observer.setOptions(options.copy(enabled = true))
        observer.subscribe()
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertEquals(FetchStatus.Fetching, fetchStatus)
        }
        advance(10)
        assertEquals(1, count)
    }

    @Test
    fun TQ_queryObserver_12_resubscribeReadsLatestDataWithoutRefetch() = runTest {
        val client = testClient()
        var count = 0
        val observer = QueryObserver(client, QueryOptions(key, staleTime = Duration.INFINITE) { delay(10); count++; "data" })
        observer.subscribe()
        observer.unsubscribe()
        assertEquals(0, count)
        assertEquals(FetchStatus.Fetching, observer.result.value.fetchStatus)
        advance(10)
        assertEquals(1, count)
        observer.subscribe()
        assertEquals(QueryStatus.Success, observer.result.value.status)
        assertEquals("data", observer.result.value.data)
        assertEquals(1, count)
    }

    @Test
    fun TQ_queryObserver_13_notifiesWhenSwitchingQuery() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions<Int>(queryKeyOf("k1")) { 1 })
        observer.subscribe()
        val results = record(observer.result)
        runCurrent()
        observer.setOptions(QueryOptions(queryKeyOf("k2")) { 2 })
        runCurrent()
        assertEquals(
            listOf(null to QueryStatus.Pending, 1 to QueryStatus.Success, null to QueryStatus.Pending, 2 to QueryStatus.Success),
            results.map { it.data to it.status }.squashed(),
        )
    }

    @Test
    fun TQ_queryObserver_15_refetchReturnsSelectedData() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions(key) { Count(1) }) { MyCount(it.count) }
        assertEquals(MyCount(1), observer.refetchAsync().data)
    }

    @Test
    fun TQ_queryObserver_17_selectRunsAgainWhenDataChanges() = runTest {
        val client = testClient()
        var count = 0
        val observer = QueryObserver(client, QueryOptions(key) { Count(count++) }) { MyCount(it.count) }
        val first = observer.refetchAsync()
        val second = observer.refetchAsync()
        assertEquals(MyCount(0), first.data)
        assertEquals(MyCount(1), second.data)
    }

    @Test
    fun TQ_queryObserver_18_selectRunsAgainWhenSelectorChanges() = runTest {
        val client = testClient()
        val options = QueryOptions(key) { Count(1) }
        val observer = QueryObserver(client, options) { MyCount(it.count) }
        observer.subscribe()
        val results = record(observer.result)
        runCurrent()
        observer.setOptions(options) { MyCount(99) }
        observer.refetchAsync()
        assertEquals(
            listOf(
                Triple(QueryStatus.Pending, true, null),
                Triple(QueryStatus.Success, false, MyCount(1)),
                Triple(QueryStatus.Success, false, MyCount(99)),
                Triple(QueryStatus.Success, true, MyCount(99)),
                Triple(QueryStatus.Success, false, MyCount(99)),
            ),
            results.map { Triple(it.status, it.isFetching, it.data) },
        )
    }

    @Test
    fun TQ_queryObserver_31_noFetchWhenNotSubscribed() = runTest {
        val client = testClient()
        var calls = 0
        QueryObserver(client, QueryOptions(key) { calls++; "data" })
        advance(0)
        assertEquals(0, calls)
    }

    @Test
    fun TQ_queryObserver_32_observerWithoutQueryFnTracksTheCache() = runTest {
        val client = testClient()
        var calls = 0
        val observer = QueryObserver(client, QueryOptions<String>(key, enabled = false))
        observer.subscribe()
        val all = record(observer.result)
        val initial = all.size
        client.fetchQuery(QueryOptions(key) { calls++; "data" })
        runCurrent()
        assertEquals(1, calls)
        val results = all.drop(initial)
        assertEquals(listOf(FetchStatus.Fetching, FetchStatus.Idle), results.map { it.fetchStatus })
        assertEquals("data", results.last().data)
    }

    @Test
    fun TQ_queryObserver_33_setOptionsOnADisabledObserverThenExternalFetch() = runTest {
        val client = testClient()
        var calls = 0
        val observer = QueryObserver(client, QueryOptions<String>(key, enabled = false))
        observer.subscribe()
        val results = record(observer.result)
        val initial = results.size
        observer.setOptions(QueryOptions(key, enabled = false, staleTime = 10.milliseconds))
        client.fetchQuery(QueryOptions(key) { calls++; "data" })
        runCurrent()
        assertEquals(1, calls)
        val after = results.drop(initial)
        assertEquals(listOf(null, "data"), after.map { it.data })
        assertTrue(after.none { it.isStale })
    }

    @Test
    fun TQ_queryObserver_35_leavingStopsRetries() = runTest {
        val client = testClient()
        var count = 0
        val observer = QueryObserver(
            client,
            QueryOptions<String>(key, retry = RetryPolicy.times(10), retryDelay = RetryDelay.fixed(50.milliseconds)) {
                count++
                throw Boom("reject")
            },
        )
        observer.subscribe()
        advance(50)
        observer.unsubscribe()
        advance(50)
        assertEquals(2, count)
    }

    @Test
    fun TQ_queryObserver_44_observerExposesItsCurrentQuery() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions(key) { "data" })
        assertEquals(key, observer.currentQuery.queryKey)
    }

    @Test
    fun TQ_queryObserver_46_noIntervalRefetchWhileUnfocused() = runTest {
        val focus = FocusManager(initiallyFocused = false)
        val client = testClient(focus = focus)
        var calls = 0
        val observer = QueryObserver(client, QueryOptions(key, refetchInterval = 10.milliseconds) { calls++; "data" })
        observer.subscribe()
        advance(30)
        assertEquals(1, calls)
    }

    @Test
    fun TQ_queryObserver_50_placeholderGetsPreviousDataWithSelect() = runTest {
        val client = testClient()
        data class Value(val value: String)
        val observer = QueryObserver(
            client,
            QueryOptions(queryKeyOf("k1"), placeholderData = { prev -> prev }) { Value("data1") },
        ) { it.value }
        observer.subscribe()
        val results = record(observer.result)
        runCurrent()
        observer.setOptions(QueryOptions(queryKeyOf("k2"), placeholderData = { prev -> prev }) { Value("data2") }) { it.value }
        runCurrent()
        val summary = results.map { Triple(it.data, it.status, it.fetchStatus) }
        assertEquals(Triple(null, QueryStatus.Pending, FetchStatus.Fetching), summary.first())
        assertEquals(Triple("data1", QueryStatus.Success, FetchStatus.Idle), summary[1])
        assertTrue(results.any { it.data == "data1" && it.isPlaceholderData && it.isFetching })
        assertEquals(Triple("data2", QueryStatus.Success, FetchStatus.Idle), summary.last())
    }

    @Test
    fun TQ_queryObserver_53_disabledObserverIsNotStale() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions<String>(key, enabled = false))
        assertFalse(observer.result.value.isStale)
    }

    @Test
    fun TQ_queryObserver_54_disabledObserverSchedulesNoTimers() = runTest {
        val client = testClient()
        client.setQueryData<String>(key, updatedAt = client.clock.now() - 20) { "data" }
        val observer = QueryObserver(
            client,
            QueryOptions<String>(key, enabled = false, staleTime = 10.milliseconds, refetchInterval = 10.milliseconds),
        )
        observer.subscribe()
        assertFalse(observer.hasTimers)
    }

    @Test
    fun TQ_queryObserver_72_backgroundErrorMakesDataStaleForFocusRefetch() = runTest {
        val focus = FocusManager()
        val client = testClient(focus = focus)
        var calls = 0
        val observer = QueryObserver(
            client,
            QueryOptions(key, staleTime = 1000.milliseconds, retry = RetryPolicy.Never) {
                calls++
                when (calls) {
                    1 -> "data"
                    2 -> throw Boom("background error")
                    else -> "new data"
                }
            },
        )
        observer.subscribe()
        runCurrent()
        assertEquals(1, calls)
        assertEquals("data", observer.result.value.data)
        assertEquals(QueryStatus.Success, observer.result.value.status)

        observer.refetchAsync()
        assertEquals(2, calls)
        assertEquals(QueryStatus.Error, observer.result.value.status)
        assertEquals("data", observer.result.value.data)

        focus.setFocused(false)
        focus.setFocused(true)
        runCurrent()
        assertEquals(3, calls)
    }

    @Test
    fun TQ_queryObserver_77_strictModeResubscribeDeduplicatesQueryFn() = runTest {
        val client = testClient()
        var calls = 0
        val observer = QueryObserver(client, QueryOptions(key) { calls++; delay(50); "data" })
        observer.subscribe()
        advance(5)
        observer.unsubscribe()
        advance(5)
        observer.subscribe()
        advance(40)
        with(client.queryState(key)!!) {
            assertEquals(QueryStatus.Success, status)
            assertEquals("data", data)
        }
        assertEquals(1, calls)
    }

    @Test
    fun TQ_queryObserver_78_cancelOnUnsubscribeRefetchesOnResubscribe() = runTest {
        val client = testClient()
        var calls = 0
        val observer = QueryObserver(client, QueryOptions(key, cancelOnUnsubscribe = true) { calls++; delay(50); "data$calls" })
        observer.subscribe()
        advance(5)
        observer.unsubscribe()
        advance(5)
        observer.subscribe()
        advance(50)
        with(client.queryState(key)!!) {
            assertEquals(QueryStatus.Success, status)
            assertEquals("data2", data)
        }
        assertEquals(2, calls)
    }

    @Test
    fun TQ_queryObserver_79_placeholderKeptWhenSelectMapsItToNull() = runTest {
        val client = testClient()
        fun options(id: String) = QueryOptions(
            queryKeyOf("observer", id),
            enabled = id != "",
            placeholderData = { prev -> prev },
        ) { listOf(id) }
        var current = "a"
        val observer = QueryObserver(client, options("a")) { items -> items.find { it == current } }
        observer.subscribe()
        runCurrent()
        assertEquals("a", observer.result.value.data)

        for (id in listOf("b", "")) {
            current = id
            repeat(2) {
                observer.setOptions(options(id)) { items -> items.find { it == id } }
                with(observer.result.value) {
                    assertEquals(QueryStatus.Success, status)
                    assertTrue(isPlaceholderData)
                    assertNull(data)
                }
            }
            runCurrent()
        }

        // A placeholder function that gives null means pending.
        observer.setOptions(options("").copy(placeholderData = { null })) { items -> items.find { it == "" } }
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertFalse(isPlaceholderData)
            assertNull(data)
        }
    }
}

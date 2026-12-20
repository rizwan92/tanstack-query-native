package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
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
        val observer = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Infinite, enabled = false) { delay(10); count++; "data" })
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
        val options = QueryOptions(key, staleTime = StaleTime.Infinite, enabled = false) { delay(10); count++; "data" }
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
        val observer = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Infinite) { delay(10); count++; "data" })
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
        observer.setOptions(QueryOptions(key, enabled = false, staleTime = StaleTime(10.milliseconds)))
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
            QueryOptions(queryKeyOf("k1"), placeholderData = { prev, _ -> prev }) { Value("data1") },
        ) { it.value }
        observer.subscribe()
        val results = record(observer.result)
        runCurrent()
        observer.setOptions(QueryOptions(queryKeyOf("k2"), placeholderData = { prev, _ -> prev }) { Value("data2") }) { it.value }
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
            QueryOptions<String>(key, enabled = false, staleTime = StaleTime(10.milliseconds), refetchInterval = 10.milliseconds),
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
            QueryOptions(key, staleTime = StaleTime(1000.milliseconds), retry = RetryPolicy.Never) {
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
            placeholderData = { prev, _ -> prev },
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
        observer.setOptions(options("").copy(placeholderData = { _, _ -> null })) { items -> items.find { it == "" } }
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertFalse(isPlaceholderData)
            assertNull(data)
        }
    }

    // ---- Wave 2 ----

    private data class Payload(val data: String, val staleTime: Long = 0)

    private data class Selected(val selected: Int)

    private data class Value(val value: String)

    @Test
    fun TQ_queryObserver_1_throwingSelectIsAnErrorAndSelectsAgainWhenItsInputComesBack() = runTest {
        val client = testClient()
        client.setQueryData<String>(key) { "cached" }
        val options = QueryOptions<String>(key, enabled = false)
        val select: (String) -> String = { throw Boom("selection failed") }
        val observer = QueryObserver(client, options, select)
        assertEquals("selection failed", observer.result.value.error?.message)
        observer.setOptions(options.copy(queryKey = queryKeyOf("observer", "other")), select)
        assertEquals(QueryStatus.Pending, observer.result.value.status)
        assertNull(observer.result.value.error)
        observer.setOptions(options, select)
        assertEquals("selection failed", observer.result.value.error?.message)
    }

    private fun EnabledFixture.enabledObserver(client: QueryClient) = QueryObserver(
        client,
        QueryOptions(key, staleTime = StaleTime.Infinite, enabledFn = { enabled }) { delay(10); count++; "data" },
    )

    private class EnabledFixture {
        var enabled = false
        var count = 0
    }

    @Test
    fun TQ_queryObserver_9_enabledCallbackTurnedOnAfterUnsubscribeIsNotRefetched() = runTest {
        val client = testClient()
        val t = EnabledFixture()
        val observer = t.enabledObserver(client)
        observer.subscribe()
        t.enabled = true
        observer.unsubscribe()
        launch { client.invalidateQueries(QueryFilters(queryKey = key), refetchType = RefetchType.Active) }
        runCurrent()
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
            assertNull(data)
        }
        assertEquals(0, t.count)
    }

    @Test
    fun TQ_queryObserver_10_enabledCallbackTurnedOnWhileObservedIsRefetchedAsActive() = runTest {
        val client = testClient()
        val t = EnabledFixture()
        val observer = t.enabledObserver(client)
        observer.subscribe()
        t.enabled = true
        launch { client.invalidateQueries(QueryFilters(queryKey = key), refetchType = RefetchType.Active) }
        runCurrent()
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertEquals(FetchStatus.Fetching, fetchStatus)
            assertNull(data)
        }
        advance(10)
        assertEquals(1, t.count)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_11_enabledCallbackValueDecidesActiveOrInactive() = runTest {
        val client = testClient()
        val t = EnabledFixture()
        val observer = t.enabledObserver(client)
        observer.subscribe()
        t.enabled = true
        launch { client.invalidateQueries(QueryFilters(queryKey = key), refetchType = RefetchType.Inactive) }
        advance(10)
        assertEquals(0, t.count) // active now, and only inactive ones refetch
        launch { client.invalidateQueries(QueryFilters(queryKey = key), refetchType = RefetchType.Active) }
        advance(10)
        assertEquals(1, t.count)
        t.enabled = false
        launch { client.invalidateQueries(QueryFilters(queryKey = key), refetchType = RefetchType.Active) }
        advance(10)
        assertEquals(1, t.count)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_19_selectDoesNotRunAgainWhenDataAndSelectorAreUnchanged() = runTest {
        val client = testClient()
        var count = 0
        val queryFn: suspend (QueryFunctionContext) -> Count = { Count(1) }
        val select: (Count) -> MyCount = { count++; MyCount(it.count) }
        val observer = QueryObserver(client, QueryOptions(key, queryFn = queryFn), select)
        observer.subscribe()
        val results = record(observer.result)
        runCurrent()
        observer.setOptions(QueryOptions(key, queryFn = queryFn), select)
        observer.refetchAsync()
        observer.unsubscribe()
        assertEquals(1, count)
        val squashed = results.squashed()
        assertEquals(4, squashed.size)
        assertEquals(listOf(QueryStatus.Pending, QueryStatus.Success, QueryStatus.Success, QueryStatus.Success), squashed.map { it.status })
        assertEquals(listOf(true, false, true, false), squashed.map { it.isFetching })
        assertEquals(listOf(null, MyCount(1), MyCount(1), MyCount(1)), squashed.map { it.data })
    }

    @Test
    fun TQ_queryObserver_20_selectDoesNotRunAgainWhenRefetchedDataIsEqual() = runTest {
        val client = testClient()
        var count = 0
        val observer = QueryObserver(client, QueryOptions(key) { Count(1) }) { count++; MyCount(it.count) }
        val first = observer.refetchAsync()
        val second = observer.refetchAsync()
        assertEquals(1, count)
        assertEquals(MyCount(1), first.data)
        assertEquals(MyCount(1), second.data)
    }

    @Test
    fun TQ_queryObserver_21_cachedSelectErrorKeepsTheResultStable() = runTest {
        val client = testClient()
        val error = Boom("selector error")
        val observer = QueryObserver<String, String>(client, QueryOptions(key, initialData = "data", enabled = false)) { throw error }
        val result = observer.result.value
        assertEquals(QueryStatus.Error, result.status)
        assertSame(error, result.error)
        advance(1)
        observer.refresh()
        assertSame(result, observer.result.value)
    }

    @Test
    fun TQ_queryObserver_22_throwingSelectorKeepsTheResultInError() = runTest {
        val client = testClient()
        val observer = QueryObserver<Count, Count>(client, QueryOptions(key) { delay(10); Count(1) }) { throw Boom("selector error") }
        observer.subscribe()
        val results = record(observer.result)
        advance(10)
        observer.refetch()
        advance(10)
        observer.unsubscribe()
        val squashed = results.squashed()
        assertEquals(listOf(QueryStatus.Pending, QueryStatus.Error, QueryStatus.Error, QueryStatus.Error), squashed.map { it.status })
        assertEquals(listOf(true, false, true, false), squashed.map { it.isFetching })
        assertTrue(squashed.all { it.data == null })
    }

    @Test
    fun TQ_queryObserver_23_throwingSelectorOnPlaceholderIsNotPlaceholderData() = runTest {
        val client = testClient()
        val observer = QueryObserver<Count, Count>(
            client,
            QueryOptions(key, placeholderData = { _, _ -> Count(0) }) { delay(10); Count(1) },
        ) { throw Boom("selector error") }
        with(observer.result.value) {
            assertTrue(isError)
            assertFalse(isPlaceholderData)
            assertNull(data)
        }
    }

    @Test
    fun TQ_queryObserver_24_throwingSelectorKeepsTheLastSelectedData() = runTest {
        val client = testClient()
        var shouldError = false
        val error = Boom("select error")
        val observer = QueryObserver(client, QueryOptions(key, retry = RetryPolicy.Never) { delay(10); if (shouldError) 2 else 1 }) { num ->
            if (shouldError) throw error
            shouldError = true
            num.toString()
        }
        observer.subscribe()
        val results = record(observer.result)
        advance(10)
        observer.refetch()
        advance(10)
        observer.unsubscribe()
        val squashed = results.squashed()
        assertEquals(4, squashed.size)
        assertEquals(listOf(QueryStatus.Pending, QueryStatus.Success, QueryStatus.Success, QueryStatus.Error), squashed.map { it.status })
        assertEquals(listOf(true, false, true, false), squashed.map { it.isFetching })
        assertEquals(listOf(null, "1", "1", "1"), squashed.map { it.data })
        assertEquals(listOf(null, null, null, error), squashed.map { it.error })
    }

    @Test
    fun TQ_queryObserver_25_selectErrorDoesNotLeakIntoAnotherQuery() = runTest {
        val client = testClient()
        val observer = QueryObserver<Count, Count>(client, QueryOptions(queryKeyOf("k1")) { delay(10); Count(1) }) { throw Boom("selector error") }
        observer.subscribe()
        advance(10)
        assertEquals(QueryStatus.Error, observer.result.value.status)
        observer.setOptions(QueryOptions(queryKeyOf("k2")) { delay(10); Count(2) }) { it }
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertNull(data)
            assertNull(error)
        }
        advance(10)
        observer.unsubscribe()
        with(observer.result.value) {
            assertEquals(QueryStatus.Success, status)
            assertEquals(Count(2), data)
            assertNull(error)
        }
    }

    @Test
    fun TQ_queryObserver_26_selectErrorDoesNotLeakThroughThePlaceholderPath() = runTest {
        val client = testClient()
        val placeholder: (Count?, Query<Count>?) -> Count? = { _, _ -> Count(0) }
        fun options(k: String, n: Int) = QueryOptions(queryKeyOf(k), placeholderData = placeholder) { delay(10); Count(n) }
        val observer = QueryObserver(client, options("a", 1)) { Selected(it.count) }
        observer.subscribe()
        advance(10)
        assertEquals(Selected(1), observer.result.value.data)
        observer.setOptions(options("b", 2)) { throw Boom("selector error") }
        assertEquals(QueryStatus.Error, observer.result.value.status)
        observer.setOptions(options("c", 3)) { Selected(it.count) }
        with(observer.result.value) {
            assertEquals(QueryStatus.Success, status)
            assertEquals(Selected(0), data)
            assertNull(error)
            assertTrue(isPlaceholderData)
        }
        advance(10)
        observer.unsubscribe()
        with(observer.result.value) {
            assertEquals(QueryStatus.Success, status)
            assertEquals(Selected(3), data)
            assertNull(error)
        }
    }

    @Test
    fun TQ_queryObserver_27_resetClearsTheSelectError() = runTest {
        val client = testClient()
        var shouldThrow = true
        val observer = QueryObserver(client, QueryOptions(key) { delay(10); Count(1) }) { if (shouldThrow) throw Boom("selector error") else it }
        observer.subscribe()
        advance(10)
        assertEquals(QueryStatus.Error, observer.result.value.status)
        shouldThrow = false
        launch { client.resetQueries(QueryFilters(queryKey = key)) }
        runCurrent()
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertNull(data)
            assertNull(error)
        }
        advance(10)
        observer.unsubscribe()
        with(observer.result.value) {
            assertEquals(QueryStatus.Success, status)
            assertEquals(Count(1), data)
            assertNull(error)
        }
    }

    @Test
    fun TQ_queryObserver_30_disabledByCallbackDoesNotFetchOnSubscribe() = runTest {
        val client = testClient()
        var calls = 0
        val observer = QueryObserver(client, QueryOptions(key, enabledFn = { false }) { calls++; "data" })
        observer.subscribe()
        runCurrent()
        observer.unsubscribe()
        assertEquals(0, calls)
    }

    @Test
    fun TQ_queryObserver_37_refetchesAtTheIntervalReturnedByAFunction() = runTest {
        val client = testClient()
        var count = 0
        val observer = QueryObserver(client, QueryOptions(key, refetchIntervalFn = { 10.milliseconds }) { count++; "data" })
        observer.subscribe()
        runCurrent()
        assertEquals(1, count)
        advance(10)
        assertEquals(2, count)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_38_refetchIntervalFunctionGetsTheQuery() = runTest {
        val client = testClient()
        val seen = mutableListOf<Query<String>>()
        val observer = QueryObserver(client, QueryOptions(key, refetchIntervalFn = { seen += it; 10.milliseconds }) { delay(10); "data" })
        observer.subscribe()
        advance(10)
        assertTrue(seen.isNotEmpty())
        assertTrue(seen.all { it === client.findQueries(QueryFilters(queryKey = key)).single() })
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_45_refetchWithThrowOnErrorThrows() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions<String>(key, retry = RetryPolicy.Never) { throw Boom("error") })
        val error = assertFailsWith<Boom> { observer.refetchAsync(throwOnError = true) }
        assertEquals("error", error.message)
    }

    /** We memoise the placeholder per input, so the first query calls it once where TanStack calls it twice. */
    @Test
    fun TQ_queryObserver_49_placeholderGetsThePreviousQueryWithSelect() = runTest {
        val client = testClient()
        val keys = mutableListOf<QueryKey?>()
        val data1 = Value("data1")
        val data2 = Value("data2")
        val observer = QueryObserver(
            client,
            QueryOptions(queryKeyOf("k1"), placeholderData = { prev, prevQuery -> keys += prevQuery?.queryKey; prev }) { data1 },
        ) { it.value }
        observer.subscribe()
        val results = record(observer.result)
        runCurrent()
        observer.setOptions(QueryOptions(queryKeyOf("k2"), placeholderData = { prev, prevQuery -> keys += prevQuery?.queryKey; prev }) { data2 }) { it.value }
        runCurrent()
        observer.unsubscribe()
        assertEquals(listOf(null, queryKeyOf("k1")), keys)
        // We also emit the placeholder's idle moment before the new fetch starts; TanStack batches it away.
        val summary = results.map { Triple(it.data, it.status, it.fetchStatus) }.squashed()
        assertEquals(Triple(null, QueryStatus.Pending, FetchStatus.Fetching), summary.first())
        assertEquals(Triple("data1", QueryStatus.Success, FetchStatus.Idle), summary[1])
        assertTrue(Triple("data1", QueryStatus.Success, FetchStatus.Fetching) in summary)
        assertEquals(Triple("data2", QueryStatus.Success, FetchStatus.Idle), summary.last())
    }

    @Test
    fun TQ_queryObserver_51_stableSelectIsNotRerunForPreviousDataPlaceholder() = runTest {
        val client = testClient()
        val data1 = Value("data1")
        val data2 = Value("data2")
        val inputs = mutableListOf<Value>()
        val stableSelect: (Value) -> String = { inputs += it; it.value }
        val observer = QueryObserver(client, QueryOptions(queryKeyOf("k1"), placeholderData = { prev, _ -> prev }) { data1 }, stableSelect)
        observer.subscribe()
        val results = record(observer.result)
        runCurrent()
        observer.setOptions(QueryOptions(queryKeyOf("k2"), placeholderData = { prev, _ -> prev }) { data2 }, stableSelect)
        runCurrent()
        observer.unsubscribe()
        assertEquals(listOf("data1", "data2"), results.mapNotNull { it.data }.squashed())
        assertTrue(results.any { it.data == "data1" && it.isPlaceholderData && it.isFetching })
        assertEquals(listOf(data1, data2), inputs)
    }

    @Test
    fun TQ_queryObserver_56_staleTimeAsAFunctionOfTheQuery() = runTest {
        val client = testClient()
        val observer = QueryObserver(
            client,
            QueryOptions(key, staleTime = StaleTime { q -> StaleTime(((q.state.value.data as Payload?)?.staleTime ?: 0).milliseconds) }) {
                delay(5)
                Payload("data", staleTime = 20)
            },
        )
        observer.subscribe()
        val results = record(observer.result)
        advance(24)
        assertFalse(results.last { it.data != null }.isStale)
        advance(1)
        assertTrue(results.last { it.data != null }.isStale)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_57_staticQueriesAreNotStale() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Static) { delay(5); Payload("data") })
        assertTrue(observer.result.value.isStale) // no data = stale
        observer.subscribe()
        val results = record(observer.result)
        advance(5)
        assertFalse(results.first { it.data != null }.isStale)
        observer.unsubscribe()
    }

    private fun FocusFixture.focusRefetches(client: QueryClient, mode: RefetchMode, staleTime: StaleTime = StaleTime.Zero): List<Query<*>> {
        val seen = mutableListOf<Query<*>>()
        val observer = QueryObserver(client, QueryOptions(key, staleTime = staleTime, refetchOnFocus = RefetchMode { seen += it; mode }) { calls++; "data" })
        observer.subscribe()
        return seen
    }

    private class FocusFixture {
        var calls = 0
    }

    @Test
    fun TQ_queryObserver_61_refetchOnFocusFunctionReturningTrueRefetchesStaleData() = runTest {
        val client = testClient()
        val t = FocusFixture()
        val seen = t.focusRefetches(client, RefetchMode.IfStale)
        runCurrent()
        client.focusManager.setFocused(false)
        client.focusManager.setFocused(true)
        runCurrent()
        assertEquals(2, t.calls)
        assertSame(client.findQueries(QueryFilters(queryKey = key)).single(), seen.single())
    }

    @Test
    fun TQ_queryObserver_62_refetchOnFocusFunctionReturningFalseDoesNotRefetch() = runTest {
        val client = testClient()
        val t = FocusFixture()
        val seen = t.focusRefetches(client, RefetchMode.Never)
        runCurrent()
        client.focusManager.setFocused(false)
        client.focusManager.setFocused(true)
        runCurrent()
        assertEquals(1, t.calls)
        assertSame(client.findQueries(QueryFilters(queryKey = key)).single(), seen.single())
    }

    @Test
    fun TQ_queryObserver_63_refetchOnFocusFunctionReturningAlwaysRefetchesFreshData() = runTest {
        val client = testClient()
        val t = FocusFixture()
        val seen = t.focusRefetches(client, RefetchMode.Always, StaleTime.Infinite)
        runCurrent()
        client.focusManager.setFocused(false)
        client.focusManager.setFocused(true)
        runCurrent()
        assertEquals(2, t.calls)
        assertEquals(1, seen.size)
    }

    @Test
    fun TQ_queryObserver_69_retryOnMountFalseDoesNotRefetchAnErroredQuery() = runTest {
        val client = testClient()
        var calls = 0
        val queryFn: suspend (QueryFunctionContext) -> String = { calls++; throw Boom("error") }
        val first = QueryObserver(client, QueryOptions(key, retry = RetryPolicy.Never, queryFn = queryFn))
        first.subscribe()
        runCurrent()
        assertEquals(1, calls)
        assertEquals(QueryStatus.Error, client.queryState(key)!!.status)
        first.unsubscribe()
        val second = QueryObserver(client, QueryOptions(key, retry = RetryPolicy.Never, retryOnMount = false, queryFn = queryFn))
        second.subscribe()
        runCurrent()
        assertEquals(1, calls)
        second.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_70_staticBlocksRefetchOnMountAlways() = runTest {
        val client = testClient()
        var calls = 0
        client.setQueryData<String>(key) { "initial" }
        val observer = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Static, refetchOnMount = RefetchMode.Always) { calls++; "data" })
        observer.subscribe()
        runCurrent()
        assertEquals(0, calls)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_71_staticWithBackgroundErrorIsNotRefetchedOnFocus() = runTest {
        val client = testClient()
        var calls = 0
        val observer = QueryObserver(
            client,
            QueryOptions(key, staleTime = StaleTime.Static, refetchOnFocus = RefetchMode.IfStale, retry = RetryPolicy.Never) {
                calls++
                if (calls == 1) "data" else throw Boom("background error")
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
        client.focusManager.setFocused(false)
        client.focusManager.setFocused(true)
        runCurrent()
        assertEquals(2, calls)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_74_isEnabledFollowsTheEnabledCallback() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions(key, enabledFn = { false }) { "data" })
        assertFalse(observer.result.value.isEnabled)
    }

    @Test
    fun TQ_queryObserver_75_isEnabledIsTrueByDefault() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions(key) { "data" })
        assertTrue(observer.result.value.isEnabled)
    }

    // ---- Wave 3: notifyOnChangeProps, cache events, optimistic results ----


    @Test
    fun TQ_queryObserver_39_notifyOnChangePropsFunctionNotifiesWhenAWatchedPropChanged() = runTest {
        val client = testClient()
        val k = queryKeyOf("observer", 39)
        client.setQueryData<String>(k) { "data" }
        val observer = QueryObserver(
            client,
            QueryOptions(k, staleTime = StaleTime.Infinite, notifyOnChangeProps = NotifyOnChangeProps { NotifyOnChangeProps(QueryResultProperty.Data) }) {
                delay(10); "new data"
            },
        )
        observer.subscribe()
        val results = record(observer.result)
        observer.refetch()
        advance(10)
        assertEquals(1, results.drop(1).size)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_40_notifyOnChangePropsFunctionIsSilentWhenWatchedPropsDidNotChange() = runTest {
        val client = testClient()
        val k = queryKeyOf("observer", 40)
        client.setQueryData<String>(k) { "data" }
        val observer = QueryObserver(
            client,
            QueryOptions(k, staleTime = StaleTime.Infinite, notifyOnChangeProps = NotifyOnChangeProps { NotifyOnChangeProps(QueryResultProperty.Data) }) {
                delay(10); "data"
            },
        )
        observer.subscribe()
        val results = record(observer.result)
        observer.refetch()
        advance(10)
        assertTrue(results.drop(1).isEmpty())
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_52_setOptionsNotifiesCacheListeners() = runTest {
        val client = testClient()
        val k = queryKeyOf("observer", 52)
        val observer = QueryObserver(client, QueryOptions<String>(k, enabled = false))
        val events = mutableListOf<QueryCacheEvent>()
        client.queryCache.subscribe { events += it }
        observer.setOptions(QueryOptions(k, enabled = false, refetchInterval = 10.milliseconds))
        val query = client.queryCache.find(QueryFilters(queryKey = k))!!
        assertEquals(listOf<QueryCacheEvent>(QueryCacheEvent.ObserverOptionsUpdated(query, observer)), events)
    }

    @Test
    fun TQ_queryObserver_64_fetchOptimisticFetchesAndReturnsTheResult() = runTest {
        val client = testClient()
        val k = queryKeyOf("observer", 64)
        val observer = QueryObserver(client, QueryOptions(k) { "data" })
        val result = observer.fetchOptimistic(QueryOptions(k) { "data" })
        assertEquals(QueryStatus.Success, result.status)
        assertEquals("data", result.data)
    }

    @Test
    fun TQ_queryObserver_65_fetchOptimisticUsesTheGivenQueryFnAfterTheQueryIsRecreated() = runTest {
        val client = testClient()
        val k = queryKeyOf("observer", 65)
        val error = Boom("401 Unauthorized")
        var calls = 0
        val options = QueryOptions<String>(k, retry = RetryPolicy.Never, staleTime = StaleTime.Infinite) { calls++; throw error }
        client.setQueryData<String>(k) { "data" }
        val observer = QueryObserver(client, options)
        observer.subscribe()
        client.removeQueries(QueryFilters(queryKey = k))
        client.queryCache.build(QueryOptions<String>(k, retry = RetryPolicy.Never)) // recreated without a query function
        // Coroutines may copy an exception across await (stack-trace recovery), so compare the message.
        assertEquals(error.message, assertFailsWith<Boom> { observer.fetchOptimistic(options) }.message)
        assertEquals(1, calls)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_66_fetchOptimisticReturnsCachedDataWhileTheFetchContinues() = runTest {
        val client = testClient()
        val k = queryKeyOf("observer", 66)
        val queryFn: suspend (QueryFunctionContext) -> String = { delay(100); "fetched" }
        val observer = QueryObserver(client, QueryOptions(k, queryFn = queryFn))
        val pending = async { observer.fetchOptimistic(QueryOptions(k, queryFn = queryFn)) }
        advance(10)
        client.setQueryData<String>(k) { "cached" }
        val result = pending.await()
        assertEquals("cached", result.data)
        assertEquals(QueryStatus.Success, result.status)
        assertEquals(FetchStatus.Fetching, result.fetchStatus)
        assertEquals(FetchStatus.Fetching, client.getQueryState<String>(k)!!.fetchStatus)
        advance(100)
        assertEquals("fetched", client.getQueryData<String>(k))
        assertEquals(FetchStatus.Idle, client.getQueryState<String>(k)!!.fetchStatus)
    }

    @Test
    fun TQ_queryObserver_67_throwOnErrorAlsoWatchesTheError() = runTest {
        // TanStack tracks the props a render reads; here the watched props are given (W3-14) and `error` joins them
        // when throwOnError is set.
        val client = testClient()
        val k = queryKeyOf("observer", 67)
        val observer = QueryObserver(
            client,
            QueryOptions<String>(
                k,
                retry = RetryPolicy.Never,
                throwOnError = true,
                notifyOnChangeProps = NotifyOnChangeProps(QueryResultProperty.Data, QueryResultProperty.Status),
            ) { throw Boom("error") },
        )
        val results = record(observer.result)
        observer.subscribe()
        runCurrent()
        val delivered = results.drop(1)
        assertEquals(1, delivered.size)
        assertEquals(QueryStatus.Error, delivered.single().status)
        assertEquals("error", delivered.single().error?.message)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_68_withoutThrowOnErrorTheErrorIsNotWatched() = runTest {
        val client = testClient()
        val k = queryKeyOf("observer", 68)
        val observer = QueryObserver(
            client,
            QueryOptions<String>(k, retry = RetryPolicy.Never, notifyOnChangeProps = NotifyOnChangeProps(QueryResultProperty.Data)) {
                throw Boom("error")
            },
        )
        val results = record(observer.result)
        observer.subscribe()
        runCurrent()
        assertTrue(results.drop(1).isEmpty())
        assertTrue(observer.getCurrentResult().isError)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_76_getOptimisticResultUpdatesTheCurrentResult() = runTest {
        val client = testClient()
        val k = queryKeyOf("observer", 76)
        val observer = QueryObserver(client, QueryOptions(k) { "data" })
        val options = client.defaultQueryOptions(QueryOptions(k) { "data" })
        assertNull(observer.getOptimisticResult(options).data)
        client.setQueryData<String>(k) { "updated" }
        assertEquals("updated", observer.getOptimisticResult(options).data)
        assertEquals("updated", observer.getCurrentResult().data)
    }
}

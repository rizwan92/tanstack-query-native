package querynative

import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.coroutines.cancellation.CancellationException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/** Ports of TanStack `query.test.tsx` (commit 40991b1). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqQueryTest {

    private val key = queryKeyOf("query")

    private fun QueryClient.query(k: QueryKey = key): Query<*> = findQueries(QueryFilters(queryKey = k, exact = true)).single()

    @Test
    fun TQ_query_1_cancelledRetryDoesNotPauseItsReplacement() = runTest {
        val client = testClient()
        val initial = async {
            runCatching {
                client.fetchQuery(QueryOptions<String>(key, retry = RetryPolicy.times(1), retryDelay = RetryDelay.fixed(100.milliseconds)) { throw Boom() })
            }
        }
        runCurrent() // the first attempt failed; the retry waits
        client.cancelQueries(key)
        val replacement = async { client.fetchQuery(QueryOptions(key) { delay(200); "fresh" }) }
        advance(100)
        assertEquals(FetchStatus.Fetching, client.queryState(key)!!.fetchStatus)
        advance(100)
        assertEquals("fresh", replacement.await())
        assertIs<CancellationException>(initial.await().exceptionOrNull())
    }

    @Test
    fun TQ_query_2_cancelledQueryIsCollectedAfterGcTime() = runTest {
        val client = testClient()
        launch {
            runCatching {
                client.fetchQuery(
                    QueryOptions<String>(key, retry = RetryPolicy.times(1), retryDelay = RetryDelay.fixed(100.milliseconds), gcTime = 200.milliseconds) {
                        throw Boom()
                    },
                )
            }
        }
        runCurrent()
        client.cancelQueries(key)
        advance(250)
        assertNull(client.queryState(key))
    }

    @Test
    fun TQ_query_6_cancellingAPausedQueryGivesACancellationError() = runTest {
        val client = testClient(online = OnlineManager(initiallyOnline = false))
        val promise = async {
            runCatching {
                client.fetchQuery(QueryOptions<String>(key, retry = RetryPolicy.times(3), retryDelay = RetryDelay.fixed(1.milliseconds)) { throw Boom() })
            }
        }
        advance(50)
        assertEquals(FetchStatus.Paused, client.queryState(key)!!.fetchStatus)
        client.cancelQueries(key)
        runCurrent()
        assertIs<CancellationException>(promise.await().exceptionOrNull())
    }

    @Test
    fun TQ_query_7_pausedInitialFetchIsCancelledWhenLastObserverLeaves() = runTest {
        val online = OnlineManager(initiallyOnline = false)
        val client = testClient(online = online)
        var count = 0
        val observer = QueryObserver(client, QueryOptions(key, cancelOnUnsubscribe = true) { count++; delay(10); "data$count" })
        observer.subscribe()
        runCurrent()
        with(client.queryState(key)!!) {
            assertEquals(FetchStatus.Paused, fetchStatus)
            assertEquals(QueryStatus.Pending, status)
        }
        observer.unsubscribe()
        with(client.queryState(key)!!) {
            assertEquals(FetchStatus.Idle, fetchStatus)
            assertEquals(QueryStatus.Pending, status)
        }
        online.setOnline(true)
        advance(11)
        assertEquals(FetchStatus.Idle, client.queryState(key)!!.fetchStatus)
        assertEquals(0, count)
    }

    @Test
    fun TQ_query_8_cancelOnLastUnsubscribeGivesFetchQueryTheOldData() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions(key) { delay(100); "data" })
        observer.subscribe()
        advance(100)
        val promise = async { client.fetchQuery(QueryOptions(key, cancelOnUnsubscribe = true) { delay(100); "data2" }) }
        advance(10)
        observer.unsubscribe()
        advance(90)
        assertEquals("data", promise.await())
        assertEquals("data", client.queryData(key))
    }

    @Test
    fun TQ_query_9_queryFnGetsItsContext() = runTest {
        val client = testClient()
        var context: QueryFunctionContext? = null
        client.fetchQuery(QueryOptions(key) { context = it; "data" })
        assertEquals(key, context!!.queryKey)
        assertNull(context!!.direction)
    }

    @Test
    fun TQ_query_11_cancelOnUnsubscribeStopsAFetchStartedByFetchQuery() = runTest {
        val client = testClient()
        launch { runCatching { client.fetchQuery(QueryOptions(key, cancelOnUnsubscribe = true) { delay(100); "data" }) } }
        advance(10)
        val observer = QueryObserver(client, QueryOptions<String>(key, enabled = false))
        observer.subscribe()
        observer.unsubscribe()
        advance(90)
        with(client.queryState(key)!!) {
            assertNull(data)
            assertEquals(QueryStatus.Pending, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
        }
    }

    @Test
    fun TQ_query_12_queryFnCoroutineIsCancelledOnceAndNotRetried() = runTest {
        val client = testClient()
        var calls = 0
        var cancelled = 0
        val promise = async {
            runCatching {
                client.fetchQuery(QueryOptions<String>(key, retry = RetryPolicy.times(3), retryDelay = RetryDelay.fixed(10.milliseconds)) {
                    calls++
                    try {
                        delay(10)
                    } catch (e: CancellationException) {
                        cancelled++
                        throw e
                    }
                    throw Boom()
                })
            }
        }
        runCurrent()
        assertEquals(0, cancelled)
        client.cancelQueries(key)
        advance(100)
        assertEquals(1, cancelled)
        assertEquals(1, calls)
        assertIs<CancellationException>(promise.await().exceptionOrNull())
    }

    @Test
    fun TQ_query_13_noRetryAfterExplicitCancel() = runTest {
        val client = testClient()
        var calls = 0
        val promise = async {
            runCatching {
                client.fetchQuery(QueryOptions<String>(key, retry = RetryPolicy.times(3), retryDelay = RetryDelay.fixed(10.milliseconds)) {
                    calls++
                    delay(10)
                    throw Boom()
                })
            }
        }
        runCurrent()
        client.cancelQueries(key)
        advance(100)
        assertEquals(1, calls)
        assertIs<CancellationException>(promise.await().exceptionOrNull())
    }

    @Test
    fun TQ_query_14_resetWhilePendingDoesNotError() = runTest {
        val client = testClient()
        var calls = 0
        val promise = async {
            runCatching {
                client.fetchQuery(QueryOptions<String>(key, retry = RetryPolicy.times(3), retryDelay = RetryDelay.fixed(10.milliseconds)) {
                    calls++
                    delay(10)
                    throw Boom()
                })
            }
        }
        runCurrent()
        assertEquals(QueryStatus.Pending, client.queryState(key)!!.status)
        client.resetQueries(QueryFilters(queryKey = key))
        advance(100)
        assertEquals(1, calls)
        with(client.queryState(key)!!) {
            assertNull(error)
            assertEquals(FetchStatus.Idle, fetchStatus)
            assertNull(data)
        }
        assertIs<CancellationException>(promise.await().exceptionOrNull())
    }

    @Test
    fun TQ_query_16_cancelledQueryCanBeRefetched() = runTest {
        val client = testClient()
        var calls = 0
        val options = QueryOptions(key) { calls++; delay(50); "data" }
        launch { runCatching { client.fetchQuery(options) } }
        advance(10)
        client.cancelQueries(key)
        advance(100)
        assertEquals(1, calls)
        assertNull(client.queryState(key)!!.error) // D30: a cancel never leaves an error

        val result = async { client.fetchQuery(options) }
        advance(50)
        assertEquals("data", result.await())
        assertNull(client.queryState(key)!!.error)
        assertEquals(2, calls)
    }

    @Test
    fun TQ_query_17_cancellingAResolvedQueryHasNoEffect() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key) { "data" })
        client.cancelQueries(key)
        advance(10)
        assertEquals("data", client.queryData(key))
    }

    @Test
    fun TQ_query_18_cancellingARejectedQueryHasNoEffect() = runTest {
        val client = testClient()
        val error = Boom("error")
        runCatching { client.fetchQuery(QueryOptions<String>(key) { throw error }) }
        client.cancelQueries(key)
        advance(10)
        assertSame(error, client.queryState(key)!!.error)
    }

    @Test
    fun TQ_query_20_refetchKeepsThePreviousStatus() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key) { "data" })
        assertEquals(QueryStatus.Success, client.queryState(key)!!.status)
        runCatching { client.fetchQuery(QueryOptions<String>(key, retry = RetryPolicy.Never) { throw Boom() }) }
        assertEquals(QueryStatus.Error, client.queryState(key)!!.status)

        launch { runCatching { client.fetchQuery(QueryOptions<String>(key, retry = RetryPolicy.Never) { delay(10); throw Boom() }) } }
        runCurrent()
        assertEquals(FetchStatus.Fetching, client.queryState(key)!!.fetchStatus)
        assertEquals(QueryStatus.Error, client.queryState(key)!!.status)
        advance(10)
        assertEquals(QueryStatus.Error, client.queryState(key)!!.status)
    }

    /**
     * Kept native difference D34: TanStack's observer re-attaches to the removed query instance on resubscribe and
     * so does not refetch (count stays 1). Ours attaches to the entry now in the cache, so the resubscribe fetches.
     */
    @Test
    fun TQ_query_21_gcTimeZeroRemovesRightAfterUnsubscribe() = runTest {
        val client = testClient()
        var count = 0
        val observer = QueryObserver(client, QueryOptions(key, gcTime = Duration.ZERO, staleTime = StaleTime.Infinite) { count++; "data" })
        observer.subscribe()
        observer.unsubscribe()
        runCurrent()
        assertTrue(client.findQueries().isEmpty())

        observer.subscribe()
        observer.unsubscribe()
        runCurrent()
        assertTrue(client.findQueries().isEmpty())
        assertEquals(2, count)
    }

    @Test
    fun TQ_query_25_observerCountTracksSubscriptions() = runTest {
        val client = testClient()
        val options = QueryOptions(key) { "data" }
        val observers = List(3) { QueryObserver(client, options) }
        val query = client.query()
        assertEquals(0, query.observerCount)
        observers.forEach { it.subscribe() }
        assertEquals(3, query.observerCount)
        observers[2].unsubscribe()
        assertEquals(2, query.observerCount)
        observers[1].unsubscribe()
        assertEquals(1, query.observerCount)
        observers[0].unsubscribe()
        assertEquals(0, query.observerCount)
    }

    @Test
    fun TQ_query_31_anExistingObserverIsNotAddedTwice() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key) { "data" })
        val query = client.query()
        val observer = QueryObserver(client, QueryOptions<String>(key))
        assertEquals(0, query.observerCount)
        observer.subscribe()
        assertEquals(1, query.observerCount)
        observer.subscribe()
        assertEquals(1, query.observerCount)
    }

    @Test
    fun TQ_query_32_removingAMissingObserverIsHarmless() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key) { "data" })
        @Suppress("UNCHECKED_CAST")
        val query = client.query() as Query<String>
        val observer = QueryObserver(client, QueryOptions<String>(key))
        assertEquals(0, query.observerCount)
        query.removeObserver(observer)
        observer.unsubscribe()
        assertEquals(0, query.observerCount)
        assertEquals("data", query.state.value.data)
    }

    @Test
    fun TQ_query_33_remainingObserversAreNotifiedWhenOneLeavesDuringAnUpdate() = runTest {
        val client = testClient()
        val options = QueryOptions<String>(key, enabled = false)
        val first = QueryObserver(client, options)
        val second = QueryObserver(client, options)
        first.subscribe()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { first.result.drop(1).collect { first.unsubscribe() } }
        second.subscribe()
        val seen = record(second.result)
        val before = seen.size
        client.setQueryData<String>(key) { "data" }
        assertEquals(before + 1, seen.size)
        assertEquals("data", second.result.value.data)
        assertEquals(1, client.query().observerCount)
    }

    @Test
    fun TQ_query_34_invalidatingTwiceDoesNotChangeTheState() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key) { "data" })
        val query = client.query()
        query.invalidate()
        assertTrue(query.state.value.isInvalidated)
        val previous = query.state.value
        query.invalidate()
        assertSame(previous, query.state.value)
    }

    @Test
    fun TQ_query_35_joiningARunningFetchWritesNoExtraState() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key) { delay(10); "data" })
        val query = client.query()
        val states = record(query.state)
        val before = states.size
        query.fetch()
        query.fetch()
        advance(10)
        assertEquals(listOf(FetchStatus.Fetching, FetchStatus.Idle), states.drop(before).map { it.fetchStatus })
    }

    @Test
    fun TQ_query_41_initialDataUpdatedAtZeroIsKept() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Infinite, initialData = "initial", initialDataUpdatedAt = 0) { "data" })
        with(client.queryState(key)!!) {
            assertEquals("initial", data)
            assertEquals(QueryStatus.Success, status)
            assertEquals(0L, dataUpdatedAt)
        }
    }

    @Test
    fun TQ_query_42_queriesThatNeverFetchedAreCollected() = runTest {
        val client = testClient()
        client.setQueryDefaults(key, QueryDefaults(gcTime = 10.milliseconds))
        client.setQueryData<String>(key) { "data" }
        assertEquals(1, client.findQueries().size)
        advance(10)
        assertTrue(client.findQueries().isEmpty())
    }

    @Test
    fun TQ_query_43_alwaysRevertsToIdleWhenCancelledOnUnsubscribe() = runTest {
        val client = testClient()
        var server = "1"
        val options = QueryOptions(key, cancelOnUnsubscribe = true) { delay(50); server }
        val observer = QueryObserver(client, options)
        observer.subscribe()
        advance(50)
        assertEquals("1", observer.result.value.data)
        assertEquals(FetchStatus.Idle, observer.result.value.fetchStatus)

        server = "1 - 2"
        launch { client.invalidateQueries(key) }
        advance(5)
        launch { client.invalidateQueries(key) }
        advance(5)
        observer.unsubscribe()
        advance(5)
        with(client.queryState(key)!!) {
            assertEquals(QueryStatus.Success, status)
            assertEquals("1", data)
            assertEquals(FetchStatus.Idle, fetchStatus)
        }

        val next = QueryObserver(client, options)
        val seen = record(next.result)
        next.subscribe()
        advance(60)
        assertEquals("1 - 2", seen.last().data)
    }

    @Test
    fun TQ_query_54_revertAfterANewObserverDoesNotOverrideItsFetch() = runTest {
        val client = testClient()
        var count = 0
        var calls = 0
        val options = QueryOptions(key, cancelOnUnsubscribe = true) { calls++; delay(50); "data" + count++ }
        val first = QueryObserver(client, options)
        first.subscribe()
        @Suppress("UNCHECKED_CAST")
        val query = client.query() as Query<String>
        val promise1 = query.fetch()
        advance(10)
        first.unsubscribe()
        val second = QueryObserver(client, options)
        second.subscribe()
        runCurrent()
        assertTrue(promise1.isCancelled)
        advance(50)
        with(query.state.value) {
            assertEquals(FetchStatus.Idle, fetchStatus)
            assertEquals(QueryStatus.Success, status)
            // TanStack's first function keeps running after the abort and takes "data0"; ours is cancelled.
            assertEquals("data0", data)
        }
        assertEquals(2, calls)
    }

    /** D11: initialData fills the query even while the prefetch runs, without counting as a data update. */
    @Test
    fun TQ_query_55_initialDataDoesNotCountAsADataUpdate() = runTest {
        val client = testClient()
        launch(start = CoroutineStart.UNDISPATCHED) { client.prefetchQuery(QueryOptions(key) { "fetched-data" }) }
        val query = client.query()
        assertEquals(FetchStatus.Fetching, query.state.value.fetchStatus)
        assertNull(query.state.value.data)
        assertEquals(0, query.state.value.dataUpdateCount)

        val observer = QueryObserver(client, QueryOptions(key, initialData = "initial-data") { "fetched-data" })
        assertEquals("initial-data", query.state.value.data)
        assertEquals(0, query.state.value.dataUpdateCount)
        assertEquals("initial-data", observer.result.value.data)
        assertFalse(observer.result.value.isFetchedAfterMount) // no fetch finished yet
        assertEquals(FetchStatus.Fetching, query.state.value.fetchStatus)

        observer.refetchAsync()
        assertEquals(1, query.state.value.dataUpdateCount)
        assertEquals("fetched-data", query.state.value.data)
        assertTrue(observer.result.value.isFetchedAfterMount)
    }

    // ---- Wave 2 ----

    @Test
    fun TQ_query_4_retryContinuesAfterFocusComesBack() = runTest {
        val focus = FocusManager()
        val client = testClient(focus = focus)
        focus.setFocused(false)
        var count = 0
        var result: String? = null
        launch {
            result = client.fetchQuery(QueryOptions(key, retry = RetryPolicy.times(3), retryDelay = RetryDelay.fixed(1.milliseconds)) {
                count++
                if (count == 3) "data$count" else throw Boom("error$count")
            })
        }
        runCurrent()
        assertNull(result)
        advance(50)
        assertNull(result) // the retry is paused while unfocused
        focus.setFocused(true)
        assertNull(result)
        advance(50)
        assertEquals("data3", result)
    }

    @Test
    fun TQ_query_26_metaIsStoredOnTheQuery() = runTest {
        val client = testClient()
        val meta = mapOf("it" to "works")
        client.fetchQuery(QueryOptions(key, meta = meta) { "data" })
        assertSame(meta, client.query().meta)
    }

    @Test
    fun TQ_query_27_metaIsReplacedByLaterOptions() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key, meta = mapOf("it" to "works")) { "data" })
        client.fetchQuery(QueryOptions(key, meta = null) { "data" })
        assertNull(client.query().meta)
    }

    @Test
    fun TQ_query_28_metaComesFromQueryDefaults() = runTest {
        val client = testClient()
        val meta = mapOf("it" to "works")
        client.setQueryDefaults(key, QueryDefaults(meta = meta))
        client.fetchQuery(QueryOptions(key) { "data" })
        assertSame(meta, client.query().meta)
    }

    @Test
    fun TQ_query_29_metaIsInTheQueryFunctionContext() = runTest {
        val client = testClient()
        val meta = mapOf("it" to "works")
        var seen: QueryMeta? = null
        client.fetchQuery(QueryOptions(key, meta = meta) { seen = it.meta; "data" })
        assertSame(meta, seen)
    }

    @Test
    fun TQ_query_40_initialDataUpdatedAtFunctionIsCalled() = runTest {
        val client = testClient()
        var calls = 0
        client.fetchQuery(QueryOptions(key, initialData = "initial", initialDataUpdatedAtFn = { calls++; null }) { "data" })
        assertEquals(1, calls)
    }

    @Test
    fun TQ_query_48_throwingStructuralSharingFailsTheFetch() = runTest {
        val client = testClient()
        var calls = 0
        launch {
            runCatching {
                client.fetchQuery(QueryOptions(key, structuralSharingFn = { _, _ -> throw Boom("Any error") }) { calls++; delay(10); "data" })
            }
        }
        runCurrent()
        assertEquals(1, calls)
        advance(10)
        assertEquals(QueryStatus.Error, client.query().state.value.status)
    }

    @Test
    fun TQ_query_52_initialDataFunctionIsCalledOnce() = runTest {
        val client = testClient()
        var calls = 0
        QueryObserver(client, QueryOptions(key, initialDataFn = { calls++; "initial data" }) { "data" })
        assertEquals(1, calls)
        assertEquals("initial data", client.query().state.value.data)
    }

    @Test
    fun TQ_query_19_aFetchStartedFromTheCacheOnSuccessIsANewFetch() = runTest {
        val k = queryKeyOf("query", 19)
        var refetch: Deferred<*>? = null
        val cache = QueryCache(
            onSuccess = { _, q ->
                @Suppress("UNCHECKED_CAST")
                if (refetch == null) refetch = (q as Query<String>).fetch()
            },
        )
        val client = testClient(queryCache = cache)
        val prefetch = launch { client.prefetchQuery(QueryOptions(k) { delay(10); "data" }) }
        runCurrent()
        val query = cache.find(QueryFilters(queryKey = k))!!
        assertTrue(query.isFetchRunning)
        advance(10)
        prefetch.join()
        assertTrue(query.isFetchRunning) // the refetch from the callback runs: the first fetch was released
        advance(10)
        refetch!!.await()
        assertEquals("data", query.state.value.data)
        assertFalse(query.isFetchRunning)
    }
}

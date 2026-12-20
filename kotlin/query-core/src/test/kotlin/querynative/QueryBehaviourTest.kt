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
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds

/** SPEC §2 and §5, B01–B22. */
@OptIn(ExperimentalCoroutinesApi::class)
class QueryBehaviourTest {

    private val key = queryKeyOf("todos")

    private fun options(api: FakeApi, key: QueryKey = this.key, staleTime: StaleTime? = null) =
        QueryOptions(key, staleTime = staleTime) { api.get() }

    // ---- §2 keys (part of B01: equal keys are one entry) ----

    @Test
    fun B01_keysCompareByContentAndMatchByPrefix() {
        assertEquals(queryKeyOf("a", 1), queryKeyOf("a", 1L))
        assertEquals(queryKeyOf(mapOf("x" to 1, "y" to 2)), queryKeyOf(mapOf("y" to 2, "x" to 1)))
        assertNotEquals(queryKeyOf("a", 1), queryKeyOf("a", "1"))
        assertTrue(queryKeyOf("activity", 42, "photos").startsWith(queryKeyOf("activity")))
        assertTrue(queryKeyOf("activity").startsWith(queryKeyOf("activity")))
        assertFalse(queryKeyOf("activity", 42).matches(queryKeyOf("activity"), exact = true))
        assertFailsWith<IllegalArgumentException> { queryKeyOf(Any()) }
    }

    @Test
    fun B01_sameKeySharesOneEntry() = runTest {
        val client = testClient()
        val api = FakeApi()
        val a = QueryObserver(client, options(api))
        val b = QueryObserver(client, options(api, key = queryKeyOf("todos")))
        a.subscribe()
        b.subscribe()
        advance(100)
        assertEquals(1, api.calls)
        assertEquals(1, client.findQueries().size)
        assertEquals("v1", a.result.value.data)
        assertEquals("v1", b.result.value.data)
    }

    // ---- cache and sharing ----

    @Test
    fun B02_runningFetchIsJoined() = runTest {
        val client = testClient()
        val api = FakeApi()
        val first = async { client.fetchQuery(options(api)) }
        val second = async { client.fetchQuery(options(api)) }
        val observer = QueryObserver(client, options(api))
        observer.subscribe()
        advance(100)
        assertEquals("v1", first.await())
        assertEquals("v1", second.await())
        assertEquals("v1", observer.result.value.data)
        assertEquals(1, api.calls)
    }

    @Test
    fun B03_everyWriteReachesAllObservers() = runTest {
        val client = testClient()
        val api = FakeApi()
        val a = QueryObserver(client, options(api, staleTime = StaleTime.Infinite))
        val b = QueryObserver(client, options(api, staleTime = StaleTime.Infinite))
        a.subscribe()
        b.subscribe()
        advance(100)

        client.setQueryData<String>(key) { "written" }
        assertEquals("written", a.result.value.data)
        assertEquals("written", b.result.value.data)

        launch { client.invalidateQueries(key, exact = true) }
        runCurrent()
        assertTrue(a.result.value.isFetching && b.result.value.isFetching)
        advance(100)
        assertEquals("v2", a.result.value.data)
        assertEquals("v2", b.result.value.data)

        client.removeQueries(QueryFilters(queryKey = key))
        assertTrue(a.result.value.isPending && b.result.value.isPending)
        assertNull(a.result.value.data)
    }

    @Test
    fun B04_equalResultsDoNotEmitAgain() = runTest {
        val client = testClient()
        val emissions = record(client.watch(QueryOptions(key, staleTime = StaleTime.Infinite) { delay(100); "same" }))
        advance(100)
        val count = emissions.size
        assertEquals("same", emissions.last().data)

        advance(500)
        client.setQueryData<String>(key) { "same" } // equal data, later time: dataUpdatedAt is ignored (D02)
        client.setQueryData<String>(queryKeyOf("other")) { "x" } // another key
        assertEquals(count, emissions.size)

        // A refetch with equal data emits only for the fetchStatus change: fetching, then idle.
        launch { client.refetchQueries() }
        advance(100)
        assertEquals(listOf(FetchStatus.Fetching, FetchStatus.Idle), emissions.drop(count).map { it.fetchStatus })
        assertEquals("same", emissions.last().data)

        client.setQueryData<String>(key) { "changed" }
        assertEquals(count + 3, emissions.size)
    }

    // ---- fetch, status and staleness ----

    @Test
    fun B05_firstLoadIsPendingFetchingThenSuccess() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, options(FakeApi()))
        observer.subscribe()
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertEquals(FetchStatus.Fetching, fetchStatus)
            assertTrue(isLoading)
            assertFalse(isFetched)
        }
        advance(100)
        with(observer.result.value) {
            assertEquals(QueryStatus.Success, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
            assertEquals("v1", data)
            assertTrue(isFetched)
            assertFalse(isLoading)
        }
    }

    @Test
    fun B06_errorWithoutDataAndAfterData() = runTest {
        val client = testClient()
        var fail = true
        val opts = QueryOptions(key, retry = RetryPolicy.Never) { if (fail) throw Boom() else "data" }
        val observer = QueryObserver(client, opts)
        observer.subscribe()
        runCurrent()
        with(observer.result.value) {
            assertEquals(QueryStatus.Error, status)
            assertTrue(error is Boom)
            assertNull(data)
        }

        fail = false
        observer.refetch()
        runCurrent()
        assertEquals("data", observer.result.value.data)
        assertNull(observer.result.value.error)

        fail = true
        observer.refetch()
        runCurrent()
        with(observer.result.value) {
            assertEquals(QueryStatus.Error, status)
            assertTrue(error is Boom)
            assertEquals("data", data)
        }
    }

    @Test
    fun B07_retriesWithDelayAndCountsFailures() = runTest {
        val client = testClient()
        var calls = 0
        val opts = QueryOptions<String>(key, retry = RetryPolicy.times(2), retryDelay = RetryDelay.fixed(1.seconds)) {
            calls++
            throw Boom("attempt $calls")
        }
        val observer = QueryObserver(client, opts)
        observer.subscribe()
        runCurrent()
        with(observer.result.value) {
            assertEquals(1, failureCount)
            assertEquals("attempt 1", failureReason?.message)
            assertEquals(QueryStatus.Pending, status)
            assertNull(error)
            assertTrue(isFetching)
        }
        advance(999)
        assertEquals(1, calls)
        advance(1)
        assertEquals(2, observer.result.value.failureCount)
        assertNull(observer.result.value.error)
        advance(1000)
        with(observer.result.value) {
            assertEquals(3, calls)
            assertEquals(3, failureCount)
            assertEquals(QueryStatus.Error, status)
            assertEquals("attempt 3", error?.message)
        }
        // Default delay: min(1000 * 2^attempt, 30000) ms.
        assertEquals(1000.milliseconds, RetryDelay.Exponential.delayFor(0, Boom()))
        assertEquals(2000.milliseconds, RetryDelay.Exponential.delayFor(1, Boom()))
        assertEquals(30.seconds, RetryDelay.Exponential.delayFor(10, Boom()))
    }

    @Test
    fun B08_dataTurnsStaleAfterStaleTimeOrInvalidation() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, options(FakeApi(latency = 0), staleTime = StaleTime(1.seconds)))
        observer.subscribe()
        runCurrent()
        assertFalse(observer.result.value.isStale)
        advance(999)
        assertFalse(observer.result.value.isStale)
        advance(1)
        assertTrue(observer.result.value.isStale)

        val forever = QueryObserver(client, options(FakeApi(latency = 0), key = queryKeyOf("forever"), staleTime = StaleTime.Infinite))
        forever.subscribe()
        runCurrent()
        advance(1_000_000)
        assertFalse(forever.result.value.isStale)
        client.invalidateQueries(QueryFilters(queryKey = queryKeyOf("forever")), refetchType = RefetchType.None)
        assertTrue(forever.result.value.isStale)
    }

    @Test
    fun B09_refetchOnMountFollowsTheRule() = runTest {
        val client = testClient()
        val api = FakeApi(latency = 0)
        client.fetchQuery(options(api))
        assertEquals(1, api.calls)

        fun mount(mode: RefetchMode, staleTime: StaleTime) =
            QueryObserver(client, QueryOptions(key, staleTime = staleTime, refetchOnMount = mode) { api.get() })
                .also { it.subscribe(); runCurrent() }

        mount(RefetchMode.IfStale, StaleTime(1.minutes)) // fresh: no fetch
        assertEquals(1, api.calls)
        mount(RefetchMode.Never, StaleTime(Duration.ZERO)) // stale but never
        assertEquals(1, api.calls)
        mount(RefetchMode.Always, StaleTime(Duration.INFINITE)) // fresh but always
        assertEquals(2, api.calls)
        advance(1)
        mount(RefetchMode.IfStale, StaleTime(Duration.ZERO)) // stale
        assertEquals(3, api.calls)
    }

    @Test
    fun B10_refetchOnFocusAndReconnectForActiveQueries() = runTest {
        val focus = FocusManager()
        val online = OnlineManager()
        val client = testClient(focus = focus, online = online)
        client.mount()
        val api = FakeApi(latency = 0)
        val inactiveApi = FakeApi(latency = 0)
        client.fetchQuery(QueryOptions(queryKeyOf("inactive")) { inactiveApi.get() })
        val observer = QueryObserver(client, options(api))
        observer.subscribe()
        runCurrent()
        assertEquals(1, api.calls)

        advance(10)
        focus.setFocused(false)
        focus.setFocused(true)
        runCurrent()
        assertEquals(2, api.calls)

        advance(10)
        online.setOnline(false)
        online.setOnline(true)
        runCurrent()
        assertEquals(3, api.calls)
        assertEquals(1, inactiveApi.calls)

        val never = QueryObserver(client, QueryOptions(queryKeyOf("never"), refetchOnFocus = RefetchMode.Never) { api.get() })
        never.subscribe()
        runCurrent()
        val before = api.calls
        advance(10)
        observer.unsubscribe()
        focus.setFocused(false)
        focus.setFocused(true)
        runCurrent()
        assertEquals(before, api.calls)
    }

    @Test
    fun B11_disabledQueryFetchesOnlyOnRefetch() = runTest {
        val client = testClient()
        val api = FakeApi()
        val observer = QueryObserver(client, QueryOptions(key, enabled = false) { api.get() })
        observer.subscribe()
        advance(1000)
        assertEquals(0, api.calls)
        assertEquals(FetchStatus.Idle, observer.result.value.fetchStatus)
        assertTrue(observer.result.value.isPending)

        observer.result.value.refetch()
        advance(100)
        assertEquals(1, api.calls)
        assertEquals("v1", observer.result.value.data)
    }

    @Test
    fun B12_refetchIntervalPollsWhileObserved() = runTest {
        val client = testClient()
        val api = FakeApi(latency = 0)
        val observer = QueryObserver(client, QueryOptions(key, refetchInterval = 1.seconds) { api.get() })
        observer.subscribe()
        runCurrent()
        assertEquals(1, api.calls)
        advance(1000)
        assertEquals(2, api.calls)
        advance(1000)
        assertEquals(3, api.calls)
        observer.unsubscribe()
        advance(5000)
        assertEquals(3, api.calls)
    }

    @Test
    fun B13_backgroundRefetchKeepsOldDataThenSwaps() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, options(FakeApi()))
        observer.subscribe()
        advance(100)
        observer.refetch()
        runCurrent()
        with(observer.result.value) {
            assertEquals("v1", data)
            assertTrue(isRefetching)
            assertFalse(isLoading)
        }
        advance(100)
        assertEquals("v2", observer.result.value.data)
        assertFalse(observer.result.value.isRefetching)
    }

    // ---- lifetime and cancellation ----

    @Test
    fun B14_inactiveQueryIsCollectedAfterGcTime() = runTest {
        val client = testClient()
        val opts = QueryOptions(key, gcTime = 1.minutes) { FakeApi(latency = 0).get() }
        val job = launch { client.watch(opts).collect {} }
        runCurrent()
        job.cancel()
        runCurrent()
        assertEquals(1, client.findQueries().size)

        advance(59_000)
        val keeper = QueryObserver(client, opts).also { it.subscribe() }
        advance(10_000) // past the first timer: kept because observed again
        assertEquals(1, client.findQueries().size)

        keeper.unsubscribe()
        advance(59_999)
        assertEquals(1, client.findQueries().size)
        advance(1)
        assertEquals(0, client.findQueries().size)
    }

    @Test
    fun B15_leavingDuringFetchDoesNotCancelIt() = runTest {
        val client = testClient()
        val api = FakeApi()
        val observer = QueryObserver(client, options(api))
        observer.subscribe()
        advance(50)
        observer.unsubscribe()
        advance(50)
        assertEquals("v1", client.getQueryData<String>(key))
        assertEquals(1, api.calls)
    }

    @Test
    fun B16_cancelQueriesRevertsWithoutError() = runTest {
        val client = testClient()
        val api = FakeApi()
        val observer = QueryObserver(client, options(api))
        observer.subscribe()
        advance(50)
        client.cancelQueries(key)
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
            assertNull(error)
        }
        advance(100)
        assertNull(observer.result.value.data)
        assertNull(observer.result.value.error)

        observer.refetch()
        advance(100)
        assertEquals("v2", observer.result.value.data)
        observer.refetch()
        advance(50)
        client.cancelQueries(QueryFilters(queryKey = key))
        with(observer.result.value) {
            assertEquals(QueryStatus.Success, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
            assertEquals("v2", data)
            assertNull(error)
        }
        advance(100)
        assertEquals("v2", observer.result.value.data)
    }

    @Test
    fun B17_cancelRefetchRestartsOrJoins() = runTest {
        val client = testClient()
        val api = FakeApi()
        val observer = QueryObserver(client, options(api))
        observer.subscribe()
        advance(50)
        observer.refetch() // cancelRefetch = true: restart
        advance(100)
        assertEquals(2, api.calls)
        assertEquals("v2", observer.result.value.data)

        observer.refetch()
        advance(50)
        val joined = async { client.refetchQueries(cancelRefetch = false) }
        advance(50)
        assertTrue(joined.isCompleted)
        assertEquals(3, api.calls)
        assertEquals("v3", observer.result.value.data)
    }

    // ---- network ----

    @Test
    fun B18_offlineFetchesPauseAndContinueOnReconnect() = runTest {
        val online = OnlineManager(initiallyOnline = false)
        val client = testClient(online = online)
        val api = FakeApi()
        val observer = QueryObserver(client, options(api))
        observer.subscribe()
        advance(1000)
        assertEquals(0, api.calls)
        assertEquals(FetchStatus.Paused, observer.result.value.fetchStatus)
        assertTrue(observer.result.value.isPending && observer.result.value.isPaused)

        online.setOnline(true)
        runCurrent()
        assertEquals(FetchStatus.Fetching, observer.result.value.fetchStatus)
        advance(100)
        assertEquals("v1", observer.result.value.data)

        // A failure while offline pauses the retries until reconnect.
        var calls = 0
        val flaky = QueryObserver(
            client,
            QueryOptions(queryKeyOf("flaky"), retry = RetryPolicy.times(1), retryDelay = RetryDelay.fixed(1.seconds)) {
                if (++calls == 1) throw Boom() else "ok"
            },
        )
        flaky.subscribe()
        runCurrent()
        online.setOnline(false)
        advance(5000)
        assertEquals(1, calls)
        assertEquals(FetchStatus.Paused, flaky.result.value.fetchStatus)
        online.setOnline(true)
        runCurrent()
        assertEquals("ok", flaky.result.value.data)
    }

    // ---- options on the observer ----

    @Test
    fun B19_initialDataFillsTheCacheAndCountsAsFresh() = runTest {
        val client = testClient()
        val api = FakeApi()
        val now = client.clock.now()
        val fresh = QueryObserver(
            client,
            QueryOptions(key, staleTime = StaleTime(1.seconds), initialData = "init", initialDataUpdatedAt = now) { api.get() },
        )
        fresh.subscribe()
        runCurrent()
        assertEquals(0, api.calls)
        assertEquals("init", fresh.result.value.data)
        assertEquals(QueryStatus.Success, fresh.result.value.status)
        assertEquals("init", client.getQueryData<String>(key))

        val old = QueryObserver(
            client,
            QueryOptions(queryKeyOf("old"), staleTime = StaleTime(1.seconds), initialData = "init", initialDataUpdatedAt = now - 2000) {
                api.get()
            },
        )
        old.subscribe()
        advance(100)
        assertEquals(1, api.calls)
        assertEquals("v1", old.result.value.data)
    }

    @Test
    fun B20_placeholderDataIsShownButNotCached() = runTest {
        val client = testClient()
        val api = FakeApi()
        val observer = QueryObserver(client, QueryOptions(queryKeyOf("item", 1), placeholderData = { _, _ -> "placeholder" }) { api.get() })
        observer.subscribe()
        runCurrent()
        with(observer.result.value) {
            assertEquals("placeholder", data)
            assertTrue(isPlaceholderData)
            assertTrue(isFetching)
        }
        assertNull(client.getQueryData<String>(queryKeyOf("item", 1)))
        advance(100)
        assertEquals("v1", observer.result.value.data)
        assertFalse(observer.result.value.isPlaceholderData)

        // Function form: keep the previous data while the key changes.
        observer.setOptions(QueryOptions(queryKeyOf("item", 2), placeholderData = { previous, _ -> previous }) { api.get() })
        runCurrent()
        with(observer.result.value) {
            assertEquals("v1", data)
            assertTrue(isPlaceholderData)
        }
        advance(100)
        assertEquals("v2", observer.result.value.data)
        assertFalse(observer.result.value.isPlaceholderData)
    }

    @Test
    fun B21_selectIsPerObserverAndSharesTheFetch() = runTest {
        val client = testClient()
        val api = FakeApi(prefix = "hello")
        val raw = QueryObserver(client, options(api))
        val length = QueryObserver(client, options(api)) { it.length }
        raw.subscribe()
        length.subscribe()
        advance(100)
        assertEquals(1, api.calls)
        assertEquals("hello1", raw.result.value.data)
        assertEquals(6, length.result.value.data)
        assertEquals("hello1", client.getQueryData<String>(key))
    }

    @Test
    fun B22_newKeyMovesTheObserver() = runTest {
        val client = testClient()
        val api = FakeApi()
        val observer = QueryObserver(client, options(api, key = queryKeyOf("a")))
        observer.subscribe()
        advance(100)
        observer.setOptions(options(api, key = queryKeyOf("b")))
        val a = client.findQueries(QueryFilters(queryKey = queryKeyOf("a"))).single()
        val b = client.findQueries(QueryFilters(queryKey = queryKeyOf("b"))).single()
        assertEquals(0, a.observerCount)
        assertEquals(1, b.observerCount)
        assertTrue(observer.result.value.isLoading)
        advance(100)
        assertEquals(2, api.calls)
        assertEquals("v2", observer.result.value.data)
    }
}

package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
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
import kotlin.time.Duration.Companion.seconds

/** SPEC §10 settled details from the TanStack comparison, D18–D31. */
@OptIn(ExperimentalCoroutinesApi::class)
class SettledDetails2Test {

    private val key = queryKeyOf("k")

    @Test
    fun D18_keyFiltersUseADeepPartialMatch() = runTest {
        val full = queryKeyOf("todos", mapOf("a" to 1, "b" to listOf(1, 2)), "x")
        assertTrue(full.matches(queryKeyOf("todos")))
        assertTrue(full.matches(queryKeyOf("todos", mapOf("b" to listOf(1)))))
        assertTrue(full.matches(queryKeyOf("todos", emptyMap<String, Any>())))
        assertFalse(full.matches(queryKeyOf("todos", mapOf("c" to null))))
        assertFalse(full.matches(queryKeyOf("todos", mapOf("a" to 2))))
        assertFalse(full.matches(queryKeyOf("todos", listOf(1))))
        assertFalse(full.matches(queryKeyOf("todos", mapOf("a" to 1)), exact = true))
        // Equality of whole keys (B01) is unchanged.
        assertNotEquals(queryKeyOf(mapOf("a" to 1)), queryKeyOf(mapOf("a" to 1, "b" to 2)))

        val client = testClient()
        client.setQueryData<String>(full) { "v" }
        client.setQueryData<String>(queryKeyOf("todos", mapOf("a" to 2))) { "w" }
        val found = client.findQueries(QueryFilters(queryKey = queryKeyOf("todos", mapOf("a" to 1))))
        assertEquals(listOf(full), found.map { it.queryKey })
    }

    @Test
    fun D18_queryAndMutationDefaultsUseTheSamePartialMatch() = runTest {
        val client = testClient()
        val done = queryKeyOf("todos", mapOf("status" to "done"))
        client.setQueryDefaults(done, QueryDefaults(queryFn = { "from defaults" }))
        client.setMutationDefaults(done, MutationOptions<String, String, Unit>(mutationFn = { v -> "default $v" }))
        val pageTwo = queryKeyOf("todos", mapOf("status" to "done", "page" to 2))

        assertEquals("from defaults", client.fetchQuery(QueryOptions<String>(pageTwo)))
        val mutation = client.mutation(MutationOptions<String, String, Unit>(mutationKey = pageTwo))
        assertEquals("default x", mutation.mutateAsync("x"))

        // A key whose map disagrees gets no defaults.
        val open = queryKeyOf("todos", mapOf("status" to "open", "page" to 2))
        val error = runCatching { client.fetchQuery(QueryOptions<String>(open, retry = RetryPolicy.Never)) }.exceptionOrNull()
        assertTrue(error is MissingQueryFunctionException, "got $error")
    }

    @Test
    fun D19_maxPagesZeroMeansNoLimit() = runTest {
        assertEquals(listOf(1, 2, 3, 4), listOf(1, 2, 3).addBounded(4, 0))
        assertEquals(listOf(4, 1, 2, 3), listOf(1, 2, 3).addBounded(4, 0, prepend = true))
        val client = testClient()
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<Int, Int>(
                queryKey = key,
                initialPageParam = 0,
                getNextPageParam = { _, _, last, _ -> last + 1 },
                maxPages = 0,
            ) { it.pageParam },
        )
        observer.subscribe()
        runCurrent()
        observer.fetchNextPageAsync()
        observer.fetchNextPageAsync()
        assertEquals(listOf(0, 1, 2), observer.result.value.pages)
    }

    @Test
    fun D20_leavingStopsRetriesAndOptInCancels() = runTest {
        val client = testClient()
        var calls = 0
        val failing = QueryOptions<String>(key, retry = RetryPolicy.times(5), retryDelay = RetryDelay.fixed(100.milliseconds)) {
            calls++
            delay(10)
            throw Boom()
        }
        val observer = QueryObserver(client, failing)
        observer.subscribe()
        advance(10) // first attempt failed; a retry waits
        assertEquals(1, calls)
        observer.unsubscribe()
        advance(1000)
        assertEquals(1, calls)
        with(client.getQueryState<String>(key)!!) {
            assertEquals(QueryStatus.Error, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
            assertEquals(1, failureCount)
        }
        QueryObserver(client, failing).subscribe() // the mount rule refetches
        runCurrent()
        assertEquals(2, calls)

        val cancelKey = queryKeyOf("cancel")
        val cancelling = QueryObserver(client, QueryOptions(cancelKey, cancelOnUnsubscribe = true) { delay(100); "late" })
        cancelling.subscribe()
        advance(50)
        cancelling.unsubscribe()
        runCurrent()
        with(client.getQueryState<String>(cancelKey)!!) {
            assertEquals(QueryStatus.Pending, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
            assertNull(error)
        }
        advance(100)
        assertNull(client.getQueryData<String>(cancelKey))
    }

    @Test
    fun D21_throwingErrorPathHooksKeepTheMutationError() = runTest {
        val reported = mutableListOf<String?>()
        val client = testClient(errorHandler = { reported += it.message })
        val observer = client.mutation(
            MutationOptions<String, Unit, Unit>(
                onError = { _, _, _ -> throw Boom("onError") },
                onSettled = { _, _, _, _ -> throw Boom("onSettled") },
            ) { throw Boom("fn") },
        )
        val thrown = assertFailsWith<Boom> { observer.mutateAsync(Unit) }
        assertEquals("fn", thrown.message)
        assertEquals("fn", observer.state.value.error?.message)
        assertEquals(listOf<String?>("onError", "onSettled"), reported)
    }

    @Test
    fun D22_mutationSetOptionsReachesTheRunningMutationAndKeyChangeResets() = runTest {
        val client = testClient()
        val log = mutableListOf<String>()
        fun options(mutationKey: QueryKey, tag: String) = MutationOptions<String, Unit, Unit>(
            mutationKey = mutationKey,
            onSuccess = { _, _, _ -> log += tag },
        ) { delay(100); "done" }

        val observer = client.mutation(options(queryKeyOf("m", 1), "old"))
        observer.mutate(Unit)
        advance(10)
        observer.setOptions(options(queryKeyOf("m", 1), "new"))
        advance(100)
        assertEquals(listOf("new"), log)
        assertTrue(observer.state.value.isSuccess)

        observer.setOptions(options(queryKeyOf("m", 2), "other"))
        assertTrue(observer.state.value.isIdle)
        assertNull(observer.state.value.data)
    }

    @Test
    fun D23_addingTheSameListenerTwiceRegistersItOnce() {
        val focus = FocusManager()
        var calls = 0
        val listener: (Boolean) -> Unit = { calls++ }
        val first = focus.addListener(listener)
        focus.addListener(listener)
        focus.setFocused(false)
        assertEquals(1, calls)
        first.dispose()
        focus.setFocused(true)
        assertEquals(1, calls)
    }

    @Test
    fun D24_refetchQueriesWithoutTypeRefetchesActiveAndInactive() = runTest {
        val client = testClient()
        val calls = mutableMapOf<String, Int>()
        fun opts(name: String, enabled: Boolean? = null) =
            QueryOptions(queryKeyOf(name), staleTime = StaleTime.Infinite, enabled = enabled) {
                calls[name] = (calls[name] ?: 0) + 1
                name
            }
        QueryObserver(client, opts("active")).subscribe()
        client.fetchQuery(opts("inactive"))
        client.setQueryData<String>(queryKeyOf("disabled")) { "x" }
        QueryObserver(client, opts("disabled", enabled = false)).subscribe()
        client.setQueryData<String>(queryKeyOf("noFn")) { "x" }
        QueryObserver(client, opts("neverFetched")) // built, never subscribed or fetched
        runCurrent()

        client.refetchQueries()
        assertEquals(mapOf("active" to 2, "inactive" to 2), calls)
        assertNull(client.getQueryState<String>(queryKeyOf("noFn"))!!.error)
    }

    @Test
    fun D25_cancelledFetchQueryReturnsThePreviousData() = runTest {
        val client = testClient()
        client.setQueryData<String>(key) { "old" }
        val pending = async { client.fetchQuery(QueryOptions(key) { delay(100); "new" }) }
        advance(10)
        client.cancelQueries(key)
        runCurrent()
        assertEquals("old", pending.await())
        assertEquals(QueryStatus.Success, client.getQueryState<String>(key)!!.status)
    }

    @Test
    fun D26_onReconnectPausedMutationsRunBeforeQueriesRefetch() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        val log = mutableListOf<String>()
        QueryObserver(client, QueryOptions(key) { log += "query"; delay(10); "q" }).subscribe()
        advance(10)
        online.setOnline(false)
        client.mutation(MutationOptions<Unit, Unit, Unit> { log += "mutation start"; delay(50); log += "mutation end" })
            .mutate(Unit)
        runCurrent()
        online.setOnline(true)
        advance(100)
        assertEquals(listOf("query", "mutation start", "mutation end", "query"), log)
    }

    @Test
    fun D27_disabledObserverIsNeverStaleAndHasNoTimers() = runTest {
        val client = testClient()
        client.setQueryData<String>(key, updatedAt = client.clock.now() - 20) { "data" }
        val observer = QueryObserver(
            client,
            QueryOptions<String>(key, enabled = false, staleTime = StaleTime(10.milliseconds), refetchInterval = 10.milliseconds),
        )
        observer.subscribe()
        assertFalse(observer.result.value.isStale)
        assertFalse(observer.hasTimers)
        assertTrue(client.findQueries(QueryFilters(stale = true)).isEmpty())

        val enabled = QueryObserver(client, QueryOptions(key, staleTime = StaleTime(10.milliseconds)) { "fresh" })
        assertTrue(enabled.result.value.isStale)
    }

    @Test
    fun D28_failedBackgroundRefetchMakesDataStale() = runTest {
        val focus = FocusManager()
        val client = testClient(focus = focus)
        var calls = 0
        val observer = QueryObserver(
            client,
            QueryOptions(key, staleTime = StaleTime(1.seconds), retry = RetryPolicy.Never) {
                calls++
                if (calls == 2) throw Boom()
                "v$calls"
            },
        )
        observer.subscribe()
        runCurrent()
        assertFalse(observer.result.value.isStale)
        observer.refetchAsync()
        with(observer.result.value) {
            assertEquals(QueryStatus.Error, status)
            assertEquals("v1", data)
            assertTrue(isStale)
        }
        focus.setFocused(false)
        focus.setFocused(true)
        runCurrent()
        assertEquals(3, calls)
        assertEquals("v3", observer.result.value.data)
    }

    @Test
    fun D29_fetchNextPageWithoutPagesFetchesTheFirstPage() = runTest {
        val client = testClient()
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<Int, Int>(
                queryKey = key,
                initialPageParam = 1,
                getNextPageParam = { _, _, last, _ -> last + 1 },
            ) { it.pageParam },
        )
        val result = observer.fetchNextPageAsync() // not subscribed: nothing loaded yet
        assertEquals(listOf(1), result.pages)
        assertEquals(listOf(1), result.data!!.pageParams)
    }

    @Test
    fun D31_unsubscribeAndResubscribeDuringOneFetchReusesIt() = runTest {
        val client = testClient()
        var calls = 0
        val observer = QueryObserver(client, QueryOptions(key) { calls++; delay(50); "data" })
        observer.subscribe()
        advance(5)
        observer.unsubscribe()
        advance(5)
        observer.subscribe()
        advance(40)
        assertEquals("data", observer.result.value.data)
        assertEquals(1, calls)

        // A retry stopped by leaving (D20) continues when an observer comes back during the fetch.
        var attempts = 0
        val retryKey = queryKeyOf("retry")
        val retrying = QueryObserver(
            client,
            QueryOptions(retryKey, retryDelay = RetryDelay.fixed(100.milliseconds)) {
                attempts++
                if (attempts == 1) throw Boom()
                "ok"
            },
        )
        retrying.subscribe()
        runCurrent()
        retrying.unsubscribe()
        advance(50)
        retrying.subscribe()
        advance(50)
        assertEquals(2, attempts)
        assertEquals("ok", retrying.result.value.data)
    }
}

package querynative

import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/** Ports of TanStack `queryClient.test.tsx` (commit 40991b1). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqQueryClientTest {

    private val key = queryKeyOf("client")
    private val key1 = queryKeyOf("client", 1)
    private val key2 = queryKeyOf("client", 2)

    private class Counter(val value: String) {
        var calls = 0
            private set
        val fn: suspend (QueryFunctionContext) -> String = { calls++; value }
    }

    // ---- defaultOptions and setQueryDefaults ----

    @Test
    fun TQ_queryClient_1_clientDefaultQueryFnIsUsed() = runTest {
        val queryFn: suspend (QueryFunctionContext) -> Any = { "data" }
        val client = testClient(defaults = DefaultOptions(queries = QueryDefaults(queryFn = queryFn)))
        assertEquals("data", client.fetchQuery(QueryOptions<String>(key)))
    }

    @Test
    fun TQ_queryClient_3_defaultOptionsAreReadable() = runTest {
        val defaults = DefaultOptions(queries = QueryDefaults(staleTime = 5.milliseconds))
        val client = testClient(defaults = defaults)
        assertSame(defaults, client.defaultOptions)
    }

    @Test
    fun TQ_queryClient_4_setQueryDefaultsDoesNotFetch() = runTest {
        val client = testClient()
        client.setQueryDefaults(key, QueryDefaults(queryFn = { "data" }))
        runCurrent()
        assertNull(client.getQueryData<String>(key))
        assertTrue(client.findQueries().isEmpty())
    }

    @Test
    fun TQ_queryClient_7_defaultsForALongerKeyDoNotApplyToAShorterKey() = runTest {
        val client = testClient()
        client.setQueryDefaults(queryKeyOf(key, "a"), QueryDefaults(queryFn = { "data" }))
        val observer = QueryObserver(client, QueryOptions<String>(queryKeyOf(key), retry = RetryPolicy.Never, enabled = false))
        assertEquals(QueryStatus.Error, observer.refetchAsync().status)
    }

    @Test
    fun TQ_queryClient_8_defaultsAlsoApplyToObservers() = runTest {
        val client = testClient()
        client.setQueryDefaults(key, QueryDefaults(queryFn = { "data" }, enabled = false))
        val observer = QueryObserver(client, QueryOptions<String>(key))
        observer.subscribe()
        runCurrent()
        assertEquals(QueryStatus.Pending, observer.result.value.status)
        assertEquals(FetchStatus.Idle, observer.result.value.fetchStatus)
    }

    // ---- setQueryData / getQueryData / ensureQueryData ----

    @Test
    fun TQ_queryClient_15_keyWithANullPartCanBeWrittenTwice() = runTest {
        val client = testClient()
        val nullKey = queryKeyOf(key, mapOf("userId" to null))
        client.setQueryData<String>(nullKey) { "Old Data" }
        client.setQueryData<String>(nullKey) { "New Data" }
        assertEquals("New Data", client.getQueryData<String>(nullKey))
    }

    @Test
    fun TQ_queryClient_26_setQueryDataKeepsFetching() = runTest {
        val client = testClient()
        launch { client.fetchQuery(QueryOptions(key) { delay(10); 23 }) }
        runCurrent()
        assertNull(client.queryState(key)!!.data)
        assertEquals(FetchStatus.Fetching, client.queryState(key)!!.fetchStatus)
        client.setQueryData<Int>(key) { 42 }
        assertEquals(42, client.queryState(key)!!.data)
        assertEquals(FetchStatus.Fetching, client.queryState(key)!!.fetchStatus)
        advance(10)
        assertEquals(23, client.queryState(key)!!.data)
        assertEquals(FetchStatus.Idle, client.queryState(key)!!.fetchStatus)
    }

    @Test
    fun TQ_queryClient_34_getQueryDataMatchesExactly() = runTest {
        val client = testClient()
        client.setQueryData<String>(queryKeyOf(key, "id")) { "bar" }
        assertNull(client.getQueryData<String>(queryKeyOf(key)))
    }

    /** null is never data (D30), so the "falsy" value is 0. */
    @Test
    fun TQ_queryClient_36_ensureReturnsFalsyCachedData() = runTest {
        val client = testClient()
        var calls = 0
        client.setQueryData<Int>(queryKeyOf(key, "id")) { 0 }
        assertEquals(0, client.ensureQueryData(QueryOptions(queryKeyOf(key, "id")) { calls++; 1 }))
        assertEquals(0, calls)
    }

    @Test
    fun TQ_queryClient_39_ensureDoesNotFetchWithInitialData() = runTest {
        val client = testClient()
        var calls = 0
        assertEquals("initial", client.ensureQueryData(QueryOptions(queryKeyOf(key, "id"), initialData = "initial") { calls++; "data" }))
        assertEquals(0, calls)
    }

    // ---- fetchQuery (rows 57–60, and the `query` aliases 76–79) ----

    private suspend fun TestScope.fetchWithGcTimeZeroIsRemoved(client: QueryClient) {
        val promise = async { client.fetchQuery(QueryOptions(key1, gcTime = Duration.ZERO) { delay(10); 1 }) }
        advance(10)
        assertEquals(1, promise.await())
        advance(1)
        assertNull(client.getQueryData<Int>(key1))
    }

    private suspend fun TestScope.fetchWithInfiniteGcTimeIsKept(client: QueryClient) {
        val promise = async { client.fetchQuery(QueryOptions(key1, gcTime = Duration.INFINITE) { delay(10); 1 }) }
        advance(10)
        val cached = client.getQueryData<Int>(key1)
        assertEquals(1, promise.await())
        assertEquals(1, cached)
        advance(10 * 60 * 1000)
        assertEquals(1, client.getQueryData<Int>(key1))
    }

    private suspend fun fetchDoesNotForceFetch(client: QueryClient) {
        client.setQueryData<String>(key) { "og" }
        assertEquals("og", client.fetchQuery(QueryOptions(key, initialData = "initial", staleTime = 100.milliseconds) { "new" }))
    }

    private suspend fun TestScope.fetchOnlyWhenOlderThanStaleTime(client: QueryClient) {
        var count = 0
        val queryFn: suspend (QueryFunctionContext) -> Int = { ++count }
        client.setQueryData<Int>(key) { count }
        assertEquals(0, client.fetchQuery(QueryOptions(key, staleTime = 100.milliseconds, queryFn = queryFn)))
        advance(10)
        assertEquals(1, client.fetchQuery(QueryOptions(key, staleTime = 10.milliseconds, queryFn = queryFn)))
        assertEquals(1, client.fetchQuery(QueryOptions(key, staleTime = 10.milliseconds, queryFn = queryFn)))
        advance(10)
        assertEquals(2, client.fetchQuery(QueryOptions(key, staleTime = 10.milliseconds, queryFn = queryFn)))
    }

    @Test
    fun TQ_queryClient_57_fetchWithGcTimeZeroThenRemoved() = runTest { fetchWithGcTimeZeroIsRemoved(testClient()) }

    @Test
    fun TQ_queryClient_58_fetchWithInfiniteGcTimeIsKept() = runTest { fetchWithInfiniteGcTimeIsKept(testClient()) }

    @Test
    fun TQ_queryClient_59_fetchQueryDoesNotForceFetch() = runTest { fetchDoesNotForceFetch(testClient()) }

    @Test
    fun TQ_queryClient_60_fetchOnlyWhenOlderThanStaleTime() = runTest { fetchOnlyWhenOlderThanStaleTime(testClient()) }

    @Test
    fun TQ_queryClient_65_fetchQueryIgnoresEnabledFalse() = runTest {
        val client = testClient()
        val counter = Counter("data")
        assertEquals("data", client.fetchQuery(QueryOptions(key, enabled = false, queryFn = counter.fn)))
        assertEquals(1, counter.calls)
    }

    @Test
    fun TQ_queryClient_68_disabledFetchQueryFetchesInsteadOfReturningStaleInitialData() = runTest {
        val client = testClient()
        val counter = Counter("fetched-data")
        assertEquals("fetched-data", client.fetchQuery(QueryOptions(key, enabled = false, initialData = "initial-data", queryFn = counter.fn)))
        assertEquals(1, counter.calls)
    }

    @Test
    fun TQ_queryClient_76_queryWithGcTimeZeroThenRemoved() = runTest { fetchWithGcTimeZeroIsRemoved(testClient()) }

    @Test
    fun TQ_queryClient_77_queryWithInfiniteGcTimeIsKept() = runTest { fetchWithInfiniteGcTimeIsKept(testClient()) }

    @Test
    fun TQ_queryClient_78_queryDoesNotForceFetch() = runTest { fetchDoesNotForceFetch(testClient()) }

    @Test
    fun TQ_queryClient_79_queryOnlyFetchesWhenOlderThanStaleTime() = runTest { fetchOnlyWhenOlderThanStaleTime(testClient()) }

    // ---- infinite queries ----

    private fun infinite(initial: Int, enabled: Boolean? = null) = InfiniteQueryOptions<Int, Int>(
        queryKey = key,
        initialPageParam = initial,
        getNextPageParam = { _, _, _, _ -> null },
        enabled = enabled,
    ) { it.pageParam }

    @Test
    fun TQ_queryClient_87_fetchInfiniteQueryReturnsAndCachesData() = runTest {
        val client = testClient()
        val expected = InfiniteData(listOf(10), listOf(10))
        assertEquals(expected, client.fetchInfiniteQuery(infinite(10)))
        assertEquals(expected, client.queryData(key))
    }

    @Test
    fun TQ_queryClient_89_infiniteQueryReturnsAndCachesData() = runTest {
        val client = testClient()
        val expected = InfiniteData(listOf(10), listOf(10))
        assertEquals(expected, client.fetchInfiniteQuery(infinite(10)))
        assertEquals(expected, client.queryData(key))
    }

    @Test
    fun TQ_queryClient_90_infiniteQueryFetchesWhenDisabled() = runTest {
        val client = testClient()
        assertEquals(InfiniteData(listOf(0), listOf(0)), client.fetchInfiniteQuery(infinite(0, enabled = false)))
    }

    @Test
    fun TQ_queryClient_103_prefetchingInfiniteQueryCachesFirstPage() = runTest {
        val client = testClient()
        val expected = InfiniteData(listOf(10), listOf(10))
        assertEquals(expected, client.fetchInfiniteQuery(infinite(10)))
        assertEquals(expected, client.queryData(key))
    }

    // ---- garbage collection of imperative fetches ----

    @Test
    fun TQ_queryClient_108_prefetchedQueryIsCollectedAfterGcTime() = runTest {
        val client = testClient()
        client.prefetchQuery(QueryOptions(key, gcTime = 10.milliseconds) { "data" })
        assertEquals("data", client.queryData(key))
        advance(15)
        assertNull(client.queryState(key))
    }

    @Test
    fun TQ_queryClient_111_fetchedQueryIsCollectedAfterGcTime() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key, gcTime = 10.milliseconds) { "data" })
        assertEquals("data", client.queryData(key))
        advance(15)
        assertNull(client.queryState(key))
    }

    @Test
    fun TQ_queryClient_112_removeQueriesWithExact() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key) { "data" })
        assertEquals("data", client.queryData(key))
        client.removeQueries(QueryFilters(queryKey = key, exact = true))
        assertNull(client.queryState(key))
    }

    // ---- cancel and refetch ----

    @Test
    fun TQ_queryClient_113_cancelRevertsAndFetchQueryGetsPreviousData() = runTest {
        val client = testClient()
        client.setQueryData<String>(key1) { "data" }
        val pending = async { client.fetchQuery(QueryOptions(key1) { delay(1000); "data2" }) }
        advance(10)
        client.cancelQueries()
        runCurrent()
        assertEquals("data", pending.await())
        assertEquals("data", client.queryState(key1)!!.data)
        assertEquals(QueryStatus.Success, client.queryState(key1)!!.status)
    }

    @Test
    fun TQ_queryClient_116_noRefetchWhenAllObserversAreDisabled() = runTest {
        val client = testClient()
        val counter = Counter("data")
        client.fetchQuery(QueryOptions(key, queryFn = counter.fn))
        QueryObserver(client, QueryOptions(key, enabled = false, queryFn = counter.fn)).subscribe()
        client.refetchQueries()
        assertEquals(1, counter.calls)
    }

    @Test
    fun TQ_queryClient_117_refetchWhenOneObserverIsEnabled() = runTest {
        val client = testClient()
        val counter = Counter("data")
        client.fetchQuery(QueryOptions(key, queryFn = counter.fn))
        QueryObserver(client, QueryOptions(key, enabled = false, queryFn = counter.fn)).subscribe()
        QueryObserver(client, QueryOptions(key, refetchOnMount = RefetchMode.Never, queryFn = counter.fn)).subscribe()
        client.refetchQueries()
        assertEquals(2, counter.calls)
    }

    /** Two queries: key1 active (two observers), key2 inactive. */
    private suspend fun twoQueries(client: QueryClient, observers: Int, initialData: String? = null): Pair<Counter, Counter> {
        val one = Counter("data1")
        val two = Counter("data2")
        client.fetchQuery(QueryOptions(key1, queryFn = one.fn))
        client.fetchQuery(QueryOptions(key2, queryFn = two.fn))
        repeat(observers) {
            QueryObserver(client, QueryOptions(key1, staleTime = Duration.INFINITE, initialData = initialData, queryFn = one.fn)).subscribe()
        }
        return one to two
    }

    @Test
    fun TQ_queryClient_118_refetchQueriesWithoutArgumentsRefetchesAll() = runTest {
        val client = testClient()
        val (one, two) = twoQueries(client, observers = 2, initialData = "initial")
        client.refetchQueries()
        assertEquals(2, one.calls)
        assertEquals(2, two.calls)
    }

    @Test
    fun TQ_queryClient_119_refetchAllFreshActiveQueries() = runTest {
        val client = testClient()
        val (one, two) = twoQueries(client, observers = 1)
        client.refetchQueries(QueryFilters(type = QueryTypeFilter.Active, stale = false))
        assertEquals(2, one.calls)
        assertEquals(1, two.calls)
    }

    /**
     * TanStack counts 4 calls for key1 because its cancelled fetches have already called the function. Ours start in
     * the client scope, so the fetches that are cancelled before they run never call it: mount and invalidation are
     * replaced, and only the last refetch runs.
     * key2 has no observers and is not invalidated, so it is fresh (D32) and not refetched.
     */
    @Test
    fun TQ_queryClient_120_refetchAllStaleQueries() = runTest {
        val client = testClient()
        val one = Counter("data1")
        val two = Counter("data2")
        client.fetchQuery(QueryOptions(key1, queryFn = one.fn))
        client.fetchQuery(QueryOptions(key2, queryFn = two.fn))
        QueryObserver(client, QueryOptions(key1, queryFn = one.fn)).subscribe()
        launch(start = CoroutineStart.UNDISPATCHED) { client.invalidateQueries(QueryFilters(queryKey = key1)) }
        client.refetchQueries(QueryFilters(stale = true))
        assertEquals(2, one.calls)
        assertEquals(1, two.calls)
        assertEquals(FetchStatus.Idle, client.queryState(key1)!!.fetchStatus)
    }

    @Test
    fun TQ_queryClient_121_refetchStaleActiveWithoutCancelling() = runTest {
        val client = testClient()
        val one = Counter("data1")
        val two = Counter("data2")
        client.fetchQuery(QueryOptions(key1, queryFn = one.fn))
        client.fetchQuery(QueryOptions(key2, queryFn = two.fn))
        launch(start = CoroutineStart.UNDISPATCHED) { client.invalidateQueries(QueryFilters(queryKey = key1)) }
        QueryObserver(client, QueryOptions(key1, queryFn = one.fn)).subscribe()
        client.refetchQueries(QueryFilters(type = QueryTypeFilter.Active, stale = true), cancelRefetch = false)
        assertEquals(2, one.calls)
        assertEquals(1, two.calls)
    }

    @Test
    fun TQ_queryClient_122_refetchQueriesWithoutArgumentsRefetchesActiveAndInactive() = runTest {
        val client = testClient()
        val (one, two) = twoQueries(client, observers = 1)
        client.refetchQueries()
        assertEquals(2, one.calls)
        assertEquals(2, two.calls)
    }

    @Test
    fun TQ_queryClient_123_refetchTypeAllRefetchesActiveAndInactive() = runTest {
        val client = testClient()
        val (one, two) = twoQueries(client, observers = 1)
        client.refetchQueries(QueryFilters(type = QueryTypeFilter.All))
        assertEquals(2, one.calls)
        assertEquals(2, two.calls)
    }

    @Test
    fun TQ_queryClient_125_refetchOnlyInactiveQueries() = runTest {
        val client = testClient()
        val (one, two) = twoQueries(client, observers = 1)
        client.refetchQueries(QueryFilters(type = QueryTypeFilter.Inactive))
        assertEquals(1, one.calls)
        assertEquals(2, two.calls)
    }

    @Test
    fun TQ_queryClient_127_refetchReturnsAtOnceWhenPaused() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        val one = Counter("data1")
        client.fetchQuery(QueryOptions(key1, queryFn = one.fn))
        online.setOnline(false)
        client.refetchQueries(QueryFilters(queryKey = key1))
        assertEquals(1, one.calls)
        assertEquals(FetchStatus.Paused, client.queryState(key1)!!.fetchStatus)
    }

    @Test
    fun TQ_queryClient_129_networkModeAlwaysRefetchesOffline() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        client.setQueryDefaults(key1, QueryDefaults(networkMode = NetworkMode.Always))
        val one = Counter("data1")
        client.fetchQuery(QueryOptions(key1, queryFn = one.fn))
        online.setOnline(false)
        client.refetchQueries(QueryFilters(queryKey = key1))
        assertEquals(2, one.calls)
    }

    @Test
    fun TQ_queryClient_136_disabledInactiveQueryIsNotRefetchedByInvalidateAll() = runTest {
        val client = testClient()
        val counter = Counter("data1")
        val observer = QueryObserver(client, QueryOptions(key, staleTime = Duration.INFINITE, enabled = false, queryFn = counter.fn))
        observer.subscribe()
        observer.unsubscribe()
        client.invalidateQueries(QueryFilters(), refetchType = RefetchType.All)
        assertEquals(0, counter.calls)
    }

    // ---- resetQueries ----

    /** The observer is subscribed before the error, so no mount refetch runs (retryOnMount is not in v0.1). */
    @Test
    fun TQ_queryClient_147_resetRefetchesQueriesMatchedByAStatePredicate() = runTest {
        val client = testClient()
        var calls = 0
        val observer = QueryObserver(client, QueryOptions(key, retry = RetryPolicy.Never) { calls++; if (calls == 1) throw Boom("error") else "data" })
        observer.subscribe()
        runCurrent()
        assertEquals(QueryStatus.Error, client.queryState(key)!!.status)
        client.resetQueries(QueryFilters(predicate = { it.state.value.status == QueryStatus.Error }))
        assertEquals(2, calls)
        assertEquals("data", client.getQueryData<String>(key))
    }

    @Test
    fun TQ_queryClient_148_resetRefetchesActiveQueriesOnly() = runTest {
        val client = testClient()
        val one = Counter("data1")
        val two = Counter("data2")
        QueryObserver(client, QueryOptions(key1, enabled = true, queryFn = one.fn)).subscribe()
        QueryObserver(client, QueryOptions(key2, enabled = false, queryFn = two.fn)).subscribe()
        runCurrent()
        client.resetQueries()
        assertEquals(2, one.calls)
        assertEquals(0, two.calls)
    }

    // ---- paused mutations and reconnect ----

    @Test
    fun TQ_queryClient_152_pausedMutationsResumeInParallel() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        online.setOnline(false)
        val orders = mutableListOf<String>()
        val first = client.mutation(MutationOptions<Int, Unit, Unit> { orders += "1start"; delay(50); orders += "1end"; 1 })
        val second = client.mutation(MutationOptions<Int, Unit, Unit> { orders += "2start"; delay(20); orders += "2end"; 2 })
        first.mutate(Unit)
        second.mutate(Unit)
        assertTrue(first.state.value.isPaused)
        assertTrue(second.state.value.isPaused)
        online.setOnline(true)
        advance(50)
        assertTrue(first.state.value.isSuccess)
        assertTrue(second.state.value.isSuccess)
        assertEquals(listOf("1start", "2start", "2end", "1end"), orders)
    }

    @Test
    fun TQ_queryClient_153_pausedMutationsOfOneScopeResumeInOrder() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        online.setOnline(false)
        val orders = mutableListOf<String>()
        val first = client.mutation(MutationOptions<Int, Unit, Unit>(scope = "scope") { orders += "1start"; delay(50); orders += "1end"; 1 })
        val second = client.mutation(MutationOptions<Int, Unit, Unit>(scope = "scope") { orders += "2start"; delay(20); orders += "2end"; 2 })
        first.mutate(Unit)
        second.mutate(Unit)
        assertTrue(first.state.value.isPaused)
        assertTrue(second.state.value.isPaused)
        online.setOnline(true)
        client.resumePausedMutations()
        advance(70)
        assertTrue(first.state.value.isSuccess)
        assertTrue(second.state.value.isSuccess)
        assertEquals(listOf("1start", "1end", "2start", "2end"), orders)
    }

    @Test
    fun TQ_queryClient_154_resumeWhileOfflineWaitsForReconnect() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        online.setOnline(false)
        val observer = client.mutation(MutationOptions<Int, Unit, Unit> { 1 })
        observer.mutate(Unit)
        assertTrue(observer.state.value.isPaused)
        client.resumePausedMutations()
        runCurrent()
        assertTrue(observer.state.value.isPaused) // still offline (D33)
        online.setOnline(true)
        advance(0)
        assertTrue(observer.state.value.isSuccess)
    }

    @Test
    fun TQ_queryClient_156_reconnectRefetchesQueriesAfterPausedMutations() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        var count = 0
        val results = mutableListOf<String>()
        QueryObserver(client, QueryOptions(key) { count++; results += "data$count"; delay(10); "data$count" }).subscribe()
        advance(10)
        assertEquals("data1", client.getQueryData<String>(key))

        online.setOnline(false)
        fun mutation(n: Int, scope: String?) = client.mutation(
            MutationOptions<Int, Unit, Unit>(scope = scope) { results += "mutation$n-start"; delay(50); results += "mutation$n-end"; n },
        )
        val observers = listOf(mutation(1, null), mutation(2, "scope"), mutation(3, "scope"))
        observers.forEach { it.mutate(Unit) }
        assertTrue(observers.all { it.state.value.isPaused })

        online.setOnline(true)
        advance(110)
        assertEquals("data2", client.getQueryData<String>(key))
        assertEquals(
            listOf(
                "data1", "mutation1-start", "mutation2-start", "mutation1-end", "mutation2-end",
                "mutation3-start", "mutation3-end", "data2",
            ),
            results,
        )
    }
}

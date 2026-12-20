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
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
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
        val defaults = DefaultOptions(queries = QueryDefaults(staleTime = StaleTime(5.milliseconds)))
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
        assertEquals("og", client.fetchQuery(QueryOptions(key, initialData = "initial", staleTime = StaleTime(100.milliseconds)) { "new" }))
    }

    private suspend fun TestScope.fetchOnlyWhenOlderThanStaleTime(client: QueryClient) {
        var count = 0
        val queryFn: suspend (QueryFunctionContext) -> Int = { ++count }
        client.setQueryData<Int>(key) { count }
        assertEquals(0, client.fetchQuery(QueryOptions(key, staleTime = StaleTime(100.milliseconds), queryFn = queryFn)))
        advance(10)
        assertEquals(1, client.fetchQuery(QueryOptions(key, staleTime = StaleTime(10.milliseconds), queryFn = queryFn)))
        assertEquals(1, client.fetchQuery(QueryOptions(key, staleTime = StaleTime(10.milliseconds), queryFn = queryFn)))
        advance(10)
        assertEquals(2, client.fetchQuery(QueryOptions(key, staleTime = StaleTime(10.milliseconds), queryFn = queryFn)))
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
    fun TQ_queryClient_67_disabledFetchQueryFetchesAndAppliesSelect() = runTest {
        val client = testClient()
        client.setQueryData<String>(key) { "cached-data" }
        val counter = Counter("fetched-data")
        val result = client.fetchQuery(QueryOptions(key, enabled = false, staleTime = StaleTime.Zero, queryFn = counter.fn)) { "$it-selected" }
        assertEquals("fetched-data-selected", result)
        assertEquals(1, counter.calls)
        assertEquals("fetched-data", client.getQueryData<String>(key))
    }

    @Test
    fun TQ_queryClient_84_selectIsAppliedToFreshCachedData() = runTest {
        val client = testClient()
        client.setQueryData<String>(key) { "cached-data" }
        val counter = Counter("fetched-data")
        val result = client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Infinite, queryFn = counter.fn)) { "$it-selected" }
        assertEquals("cached-data-selected", result)
        assertEquals(0, counter.calls)
    }

    @Test
    fun TQ_queryClient_85_selectIsAppliedToFetchedData() = runTest {
        data class Item(val value: String)
        val client = testClient()
        var calls = 0
        val result = client.fetchQuery(QueryOptions(key) { calls++; Item("fetched-data") }) { it.value.uppercase() }
        assertEquals("FETCHED-DATA", result)
        assertEquals(1, calls)
        assertEquals(Item("fetched-data"), client.getQueryData<Item>(key))
    }

    @Test
    fun TQ_queryClient_91_infiniteFetchesWhenDisabledAndAppliesSelect() = runTest {
        val client = testClient()
        client.setQueryData<InfiniteData<String, Int>>(key) { InfiniteData(listOf("cached-page"), listOf(0)) }
        var calls = 0
        val options = InfiniteQueryOptions<String, Int>(key, initialPageParam = 0, getNextPageParam = { _, _, _, _ -> null }, enabled = false) {
            calls++
            "'fetched-${it.pageParam}"
        }
        val result = client.fetchInfiniteQuery(options) { data -> data.pages.map { "$it-selected" } }
        assertEquals(listOf("'fetched-0-selected"), result)
        assertEquals(1, calls)
    }

    @Test
    fun TQ_queryClient_97_selectIsAppliedToInfiniteData() = runTest {
        val client = testClient()
        val options = InfiniteQueryOptions<Int, Int>(key, initialPageParam = 10, getNextPageParam = { _, _, _, _ -> null }) { it.pageParam }
        assertEquals(listOf(20), client.fetchInfiniteQuery(options) { data -> data.pages.map { it * 2 } })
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
            QueryObserver(client, QueryOptions(key1, staleTime = StaleTime.Infinite, initialData = initialData, queryFn = one.fn)).subscribe()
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
        val observer = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Infinite, enabled = false, queryFn = counter.fn))
        observer.subscribe()
        observer.unsubscribe()
        client.invalidateQueries(QueryFilters(), refetchType = RefetchType.All)
        assertEquals(0, counter.calls)
    }

    // ---- resetQueries ----

    @Test
    fun TQ_queryClient_147_resetRefetchesQueriesMatchedByAStatePredicate() = runTest {
        val client = testClient()
        var calls = 0
        val queryFn: suspend (QueryFunctionContext) -> String = { calls++; if (calls == 1) throw Boom("error") else "data" }
        assertFailsWith<Boom> { client.fetchQuery(QueryOptions(key, retry = RetryPolicy.Never, queryFn = queryFn)) }
        val observer = QueryObserver(client, QueryOptions(key, retry = RetryPolicy.Never, retryOnMount = false, queryFn = queryFn))
        observer.subscribe()
        runCurrent()
        assertEquals(1, calls) // retryOnMount = false: no mount refetch of the error
        client.resetQueries(QueryFilters(predicate = { it.state.value.status == QueryStatus.Error }))
        assertEquals(2, calls)
        assertEquals("data", client.getQueryData<String>(key))
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryClient_148_resetRefetchesActiveQueriesOnly() = runTest {
        val client = testClient()
        val one = Counter("data1")
        val two = Counter("data2")
        QueryObserver(client, QueryOptions(key1, enabled = true, queryFn = one.fn)).subscribe()
        QueryObserver(client, QueryOptions(key2, enabled = false, queryFn = two.fn)).subscribe()
        val skip = QueryObserver(client, QueryOptions<String>(queryKeyOf("client", 3), queryFn = skipToken))
        skip.subscribe()
        runCurrent()
        val skipResults = record(skip.result)
        client.resetQueries()
        assertEquals(2, one.calls)
        assertEquals(0, two.calls)
        assertEquals(1, skipResults.size) // the skipToken observer was never notified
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

    // ---- Wave 2 ----

    // ---- Wave 2: queryKeyHashFn, structuralSharing, static, skipToken, function options, meta, throwOnError ----

    @Test
    fun TQ_queryClient_16_setQueryDataUsesTheDefaultKeyHashFunction() = runTest {
        val client = testClient(DefaultOptions(queries = QueryDefaults(queryKeyHashFn = { "someKey" })))
        client.setQueryData<String>(key) { "data" }
        assertEquals("data", client.getQueryData<String>(key))
        assertEquals("someKey", client.findQueries(QueryFilters(queryKey = key)).single().queryHash)
    }

    @Test
    fun TQ_queryClient_24_structuralSharingFalseKeepsTheNewInstance() = runTest {
        data class Flag(val value: Boolean)
        val client = testClient(DefaultOptions(queries = QueryDefaults(structuralSharing = false)))
        val oldData = Flag(true)
        val newData = Flag(true)
        client.setQueryData<Flag>(key) { oldData }
        client.setQueryData<Flag>(key) { newData }
        assertSame(newData, client.getQueryData<Flag>(key))
    }

    @Test
    fun TQ_queryClient_25_customStructuralSharingFunction() = runTest {
        class Stamp(val time: Long) // no equals: only the custom function decides
        val sharing: (Any?, Any) -> Any = { prev, next ->
            if (prev is Stamp && next is Stamp && prev.time == next.time) prev else next
        }
        val client = testClient(DefaultOptions(queries = QueryDefaults(structuralSharingFn = sharing)))
        val oldData = Stamp(20220719)
        client.setQueryData<Stamp>(key) { oldData }
        client.setQueryData<Stamp>(key) { Stamp(20220719) }
        assertSame(oldData, client.getQueryData<Stamp>(key))
        val distinct = Stamp(20211225)
        client.setQueryData<Stamp>(key) { distinct }
        assertSame(distinct, client.getQueryData<Stamp>(key))
    }

    @Test
    fun TQ_queryClient_40_staticReturnsCachedData() = runTest {
        val client = testClient()
        val counter = Counter("data")
        client.setQueryData<String>(key + "id") { "bar" }
        assertEquals("bar", client.fetchQuery(QueryOptions(key + "id", staleTime = StaleTime.Static, queryFn = counter.fn)))
        assertEquals(0, counter.calls)
    }

    @Test
    fun TQ_queryClient_42_staticWithoutDataFetchesOnce() = runTest {
        val client = testClient()
        val counter = Counter("data")
        assertEquals("data", client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Static, queryFn = counter.fn)))
        assertEquals(1, counter.calls)
    }

    @Test
    fun TQ_queryClient_43_staticWithInitialDataDoesNotFetch() = runTest {
        val client = testClient()
        val counter = Counter("data")
        assertEquals("initial", client.fetchQuery(QueryOptions(key + "id", staleTime = StaleTime.Static, initialData = "initial", queryFn = counter.fn)))
        assertEquals(0, counter.calls)
    }

    @Test
    fun TQ_queryClient_44_staticCanBeRevalidatedByACallWithStaleTimeZero() = runTest {
        val client = testClient()
        var value = "data-1"
        var calls = 0
        val queryFn: suspend (QueryFunctionContext) -> String = { calls++; value }
        assertEquals("data-1", client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Static, queryFn = queryFn)))
        assertEquals(1, calls)
        value = "data-2"
        launch { client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Zero, queryFn = queryFn)) }
        runCurrent()
        assertEquals(2, calls)
        assertEquals("data-2", client.getQueryData<String>(key))
    }

    private fun pagesOptions(
        k: QueryKey,
        staleTime: StaleTime?,
        queryFn: suspend (PageContext<Int>) -> String,
    ) = InfiniteQueryOptions(k, initialPageParam = 1, getNextPageParam = { _, _, _, _ -> null }, staleTime = staleTime, queryFn = queryFn)

    @Test
    fun TQ_queryClient_48_infiniteStaticReturnsCachedData() = runTest {
        val client = testClient()
        var calls = 0
        client.setQueryData<InfiniteData<String, Int>>(key + "id") { InfiniteData(listOf("bar"), listOf(0)) }
        val data = client.fetchInfiniteQuery(pagesOptions(key + "id", StaleTime.Static) { calls++; "data" })
        assertEquals(InfiniteData(listOf("bar"), listOf(0)), data)
        assertEquals(0, calls)
    }

    @Test
    fun TQ_queryClient_49_infiniteStaticWithoutDataFetchesTheFirstPage() = runTest {
        val client = testClient()
        var calls = 0
        val data = client.fetchInfiniteQuery(pagesOptions(key + "id", StaleTime.Static) { calls++; "data" })
        assertEquals(InfiniteData(listOf("data"), listOf(1)), data)
        assertEquals(1, calls)
    }

    @Test
    fun TQ_queryClient_56_fetchQueryReadsStaticDataEvenWhenInvalidated() = runTest {
        val client = testClient()
        data class Data(val data: String)
        var calls = 0
        val queryFn: suspend (QueryFunctionContext) -> Data = { calls++; Data("data") }
        val first = client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Static, queryFn = queryFn))
        assertEquals("data", first.data)
        client.invalidateQueries(QueryFilters(queryKey = key), refetchType = RefetchType.None)
        val second = client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Static, queryFn = queryFn))
        assertEquals(1, calls)
        assertSame(first, second)
    }

    @Test
    fun TQ_queryClient_61_fetchQueryPassesNewMetaEachCall() = runTest {
        val client = testClient()
        val first = client.fetchQuery(QueryOptions<Any>(key, meta = mapOf("foo" to true)) { it.meta!! })
        assertEquals(mapOf("foo" to true), first)
        val second = client.fetchQuery(QueryOptions<Any>(key, meta = mapOf("foo" to false)) { it.meta!! })
        assertEquals(mapOf("foo" to false), second)
    }

    @Test
    fun TQ_queryClient_66_fetchQueryIgnoresAnEnabledCallback() = runTest {
        val client = testClient()
        val counter = Counter("data")
        assertEquals("data", client.fetchQuery(QueryOptions(key, enabledFn = { false }, queryFn = counter.fn)))
        assertEquals(1, counter.calls)
    }

    @Test
    fun TQ_queryClient_69_skipTokenWithoutCachedDataThrows() = runTest {
        val client = testClient()
        var selects = 0
        val error = assertFailsWith<MissingQueryFunctionException> {
            client.fetchQuery(QueryOptions<String>(key, queryFn = skipToken)) { selects++; it.length }
        }
        assertTrue(error.message!!.contains("Missing queryFn"))
        assertEquals(0, selects)
    }

    @Test
    fun TQ_queryClient_70_skipTokenReturnsCachedStaticData() = runTest {
        val client = testClient()
        client.setQueryData<String>(key) { "cached-data" }
        val result = client.fetchQuery(QueryOptions<String>(key, staleTime = StaleTime.Static, queryFn = skipToken)) { it.length }
        assertEquals("cached-data".length, result)
    }

    @Test
    fun TQ_queryClient_71_skipTokenAndEnabledFalseReturnCachedData() = runTest {
        data class Item(val value: String)
        val client = testClient()
        client.setQueryData<Item>(key) { Item("cached-data") }
        val result = client.fetchQuery(QueryOptions<Item>(key, enabled = false, staleTime = StaleTime.Static, queryFn = skipToken)) { it.value.uppercase() }
        assertEquals("CACHED-DATA", result)
    }

    @Test
    fun TQ_queryClient_72_skipTokenWithNoCachedDataThrows() = runTest {
        val client = testClient()
        assertFailsWith<MissingQueryFunctionException> { client.fetchQuery(QueryOptions<String>(queryKeyOf("fresh"), queryFn = skipToken)) }
    }

    @Test
    fun TQ_queryClient_73_enabledCallbackReturningFalseStillFetches() = runTest {
        val client = testClient()
        val counter = Counter("fetched-data")
        client.setQueryData<String>(key) { "cached-data" }
        assertEquals("fetched-data", client.fetchQuery(QueryOptions(key, enabledFn = { false }, queryFn = counter.fn)))
        assertEquals(1, counter.calls)
    }

    @Test
    fun TQ_queryClient_74_enabledCallbackReturningTrueFetchesStaleData() = runTest {
        val client = testClient()
        client.setQueryData<String>(key) { "old-data" }
        advance(1)
        val counter = Counter("new-data")
        assertEquals("new-data", client.fetchQuery(QueryOptions(key, enabledFn = { true }, staleTime = StaleTime.Zero, queryFn = counter.fn)))
        assertEquals(1, counter.calls)
    }

    @Test
    fun TQ_queryClient_75_staticIsReadFromCacheEvenWhenInvalidated() = runTest {
        val client = testClient()
        val counter = Counter("data")
        val first = client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Static, queryFn = counter.fn))
        client.invalidateQueries(QueryFilters(queryKey = key), refetchType = RefetchType.None)
        val second = client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Static, queryFn = counter.fn))
        assertEquals(1, counter.calls)
        assertSame(first, second)
    }

    @Test
    fun TQ_queryClient_80_staleTimeFunctionIsEvaluatedOnce() = runTest {
        val client = testClient()
        var staleTimeCalls = 0
        client.setQueryData<String>(key) { "old-data" }
        advance(1)
        val counter = Counter("new-data")
        val result = client.fetchQuery(QueryOptions(key, staleTime = StaleTime { staleTimeCalls++; StaleTime.Zero }, queryFn = counter.fn))
        assertEquals("new-data", result)
        assertEquals(1, counter.calls)
        assertEquals(1, staleTimeCalls)
    }

    @Test
    fun TQ_queryClient_81_queryPassesNewMetaEachCall() = runTest {
        val client = testClient()
        assertEquals(mapOf("foo" to true), client.fetchQuery(QueryOptions<Any>(key, meta = mapOf("foo" to true)) { it.meta!! }))
        assertEquals(mapOf("foo" to false), client.fetchQuery(QueryOptions<Any>(key, meta = mapOf("foo" to false)) { it.meta!! }))
    }

    @Test
    fun TQ_queryClient_92_infiniteSkipTokenReturnsCachedData() = runTest {
        val client = testClient()
        client.setQueryData<InfiniteData<String, Int>>(key) { InfiniteData(listOf("page-1"), listOf(0)) }
        val options = InfiniteQueryOptions<String, Int>(key, initialPageParam = 0, getNextPageParam = { _, _, _, _ -> null }, staleTime = StaleTime.Static, queryFn = skipToken)
        assertEquals(InfiniteData(listOf("page-1"), listOf(0)), client.fetchInfiniteQuery(options))
    }

    @Test
    fun TQ_queryClient_93_infiniteSkipTokenWithoutCachedDataThrows() = runTest {
        val client = testClient()
        var selects = 0
        val options = InfiniteQueryOptions<String, Int>(key, initialPageParam = 0, getNextPageParam = { _, _, _, _ -> null }, queryFn = skipToken)
        assertFailsWith<MissingQueryFunctionException> { client.fetchInfiniteQuery(options) { selects++; it.pages.size } }
        assertEquals(0, selects)
    }

    @Test
    fun TQ_queryClient_94_infiniteSkipTokenWithNoCachedDataThrows() = runTest {
        val client = testClient()
        val options = InfiniteQueryOptions<String, Int>(queryKeyOf("fresh"), initialPageParam = 0, getNextPageParam = { _, _, _, _ -> null }, queryFn = skipToken)
        assertFailsWith<MissingQueryFunctionException> { client.fetchInfiniteQuery(options) }
    }

    @Test
    fun TQ_queryClient_95_infiniteStaleTimeFunctionRefetchesWhenStale() = runTest {
        data class Page(val value: String, val staleTime: Long)
        val client = testClient()
        client.setQueryData<InfiniteData<Page, Int>>(key) { InfiniteData(listOf(Page("old-page", 0)), listOf(0)) }
        advance(1)
        var staleTimeCalls = 0
        var calls = 0
        val options = InfiniteQueryOptions<Page, Int>(
            key,
            initialPageParam = 0,
            getNextPageParam = { _, _, _, _ -> null },
            staleTime = StaleTime { q ->
                staleTimeCalls++
                @Suppress("UNCHECKED_CAST")
                val data = q.state.value.data as InfiniteData<Page, Int>?
                StaleTime((data?.pages?.firstOrNull()?.staleTime ?: 0).milliseconds)
            },
        ) { calls++; Page("new-page-${it.pageParam}", 0) }
        assertEquals(InfiniteData(listOf(Page("new-page-0", 0)), listOf(0)), client.fetchInfiniteQuery(options))
        assertEquals(1, staleTimeCalls)
        assertEquals(1, calls)
    }

    @Test
    fun TQ_queryClient_96_infiniteStaticIsReadFromCacheEvenWhenInvalidated() = runTest {
        val client = testClient()
        var calls = 0
        val options = InfiniteQueryOptions<String, Int>(key, initialPageParam = 0, getNextPageParam = { _, _, _, _ -> null }, staleTime = StaleTime.Static) {
            calls++
            "fetched-${it.pageParam}"
        }
        val first = client.fetchInfiniteQuery(options)
        assertEquals(InfiniteData(listOf("fetched-0"), listOf(0)), first)
        client.invalidateQueries(QueryFilters(queryKey = key), refetchType = RefetchType.None)
        val second = client.fetchInfiniteQuery(options)
        assertEquals(1, calls)
        assertSame(first, second)
    }

    @Test
    fun TQ_queryClient_126_refetchQueriesThrowsWithThrowOnError() = runTest {
        val client = testClient()
        runCatching { client.fetchQuery(QueryOptions<String>(key1, retry = RetryPolicy.Never) { throw Boom("error") }) }
        val error = assertFailsWith<Boom> { client.refetchQueries(QueryFilters(queryKey = key1), throwOnError = true) }
        assertEquals("error", error.message)
    }

    @Test
    fun TQ_queryClient_128_pausedQueryWithThrowOnErrorClearedSilently() = runTest {
        val online = OnlineManager()
        var unhandled: Throwable? = null
        val client = testClient(online = online, errorHandler = { unhandled = it })
        client.fetchQuery(QueryOptions(key1) { "data1" })
        online.setOnline(false)
        client.refetchQueries(QueryFilters(queryKey = key1), throwOnError = true) // a paused fetch is not awaited
        assertEquals(FetchStatus.Paused, client.queryState(key1)!!.fetchStatus)
        client.clear()
        advance(0)
        assertNull(unhandled)
    }

    @Test
    fun TQ_queryClient_130_refetchQueriesSkipsStaticQueries() = runTest {
        val client = testClient()
        val counter = Counter("data1")
        client.fetchQuery(QueryOptions(key, queryFn = counter.fn))
        assertEquals(1, counter.calls)
        val observer = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Static, queryFn = counter.fn))
        observer.subscribe()
        client.refetchQueries()
        assertEquals(1, counter.calls)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryClient_137_invalidateAllSkipsInactiveSkipTokenQueries() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions<String>(key, staleTime = StaleTime.Infinite, queryFn = skipToken))
        client.setQueryData<String>(key) { "data1" }
        observer.subscribe()
        observer.unsubscribe()
        assertEquals(1, client.queryState(key)!!.dataUpdateCount)
        client.invalidateQueries(refetchType = RefetchType.All)
        assertEquals(1, client.queryState(key)!!.dataUpdateCount)
    }

    @Test
    fun TQ_queryClient_140_invalidateRefetchesStaticQueriesWithoutData() = runTest {
        val client = testClient()
        var calls = 0
        val observer = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Static, retry = RetryPolicy.Never) {
            calls++
            if (calls == 1) throw Boom("error") else "data"
        })
        observer.subscribe()
        runCurrent()
        assertEquals(1, calls)
        assertEquals(QueryStatus.Error, client.queryState(key)!!.status)
        client.invalidateQueries(QueryFilters(queryKey = key))
        assertEquals(2, calls)
        assertEquals("data", client.getQueryData<String>(key))
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryClient_141_invalidateDoesNotRefetchStaticQueries() = runTest {
        val client = testClient()
        val counter = Counter("data1")
        client.fetchQuery(QueryOptions(key, queryFn = counter.fn))
        val observer = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Static, queryFn = counter.fn))
        observer.subscribe()
        client.invalidateQueries()
        assertEquals(1, counter.calls)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryClient_142_resetRefetchesActiveStaticQueries() = runTest {
        val client = testClient()
        val counter = Counter("data")
        client.fetchQuery(QueryOptions(key, queryFn = counter.fn))
        val observer = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Static, queryFn = counter.fn))
        observer.subscribe()
        assertEquals(1, counter.calls)
        client.resetQueries(QueryFilters(queryKey = key))
        assertEquals(2, counter.calls)
        assertEquals("data", client.getQueryData<String>(key))
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryClient_143_resetToInitialDataDoesNotRefetchStaticQueries() = runTest {
        val client = testClient()
        var calls = 0
        val observer = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Static, initialData = 0) { calls++; 1 })
        observer.subscribe()
        client.setQueryData<Int>(key) { 2 }
        client.resetQueries(QueryFilters(queryKey = key))
        assertEquals(0, calls)
        assertEquals(0, client.getQueryData<Int>(key))
        observer.unsubscribe()
    }

    // ---- Wave 3: cache API ----

    @Test
    fun TQ_queryClient_9_setQueryDefaultsReplacesTheEntryForTheSameKey() = runTest {
        val client = testClient()
        client.setQueryDefaults(key, QueryDefaults(queryFn = { "data" }))
        client.setQueryDefaults(key, QueryDefaults(retry = RetryPolicy.Never))
        val defaults = client.getQueryDefaults(key)
        assertSame(RetryPolicy.Never, defaults.retry)
        assertNull(defaults.queryFn)
    }

    @Test
    fun TQ_queryClient_10_clientDefaultsAreMergedIntoTheOptions() = runTest {
        val queryFn: suspend (QueryFunctionContext) -> Any = { "data" }
        val client = testClient(defaults = DefaultOptions(queries = QueryDefaults(queryFn = queryFn)))
        assertNotNull(client.defaultQueryOptions(QueryOptions<String>(key)).queryFn)
        assertEquals("data", client.fetchQuery(QueryOptions<String>(key)))
    }

    @Test
    fun TQ_queryClient_12_defaultQueryOptionsLeavesNetworkModeUnset() = runTest {
        val client = testClient(defaults = DefaultOptions(queries = QueryDefaults(staleTime = StaleTime(1000.milliseconds))))
        assertNull(client.defaultQueryOptions(QueryOptions<String>(key)).networkMode)
    }

    @Test
    fun TQ_queryClient_27_setQueriesDataUpdatesEveryMatchingQuery() = runTest {
        val client = testClient()
        client.setQueryData<Int>(queryKeyOf("key", 1)) { 1 }
        client.setQueryData<Int>(queryKeyOf("key", 2)) { 2 }
        val result = client.setQueriesData<Int>(QueryFilters(queryKey = queryKeyOf("key"))) { old -> old?.plus(5) }
        assertEquals(listOf(queryKeyOf("key", 1) to 6, queryKeyOf("key", 2) to 7), result)
        assertEquals(6, client.getQueryData<Int>(queryKeyOf("key", 1)))
        assertEquals(7, client.getQueryData<Int>(queryKeyOf("key", 2)))
    }

    @Test
    fun TQ_queryClient_28_setQueriesDataAcceptsFilters() = runTest {
        val client = testClient()
        client.setQueryData<Int>(queryKeyOf("key", 1)) { 1 }
        client.setQueryData<Int>(queryKeyOf("key", 2)) { 2 }
        val query1 = client.queryCache.find(QueryFilters(queryKey = queryKeyOf("key", 1)))
        val result = client.setQueriesData<Int>(QueryFilters(predicate = { it === query1 })) { old -> old!! + 5 }
        assertEquals(listOf(queryKeyOf("key", 1) to 6), result)
        assertEquals(6, client.getQueryData<Int>(queryKeyOf("key", 1)))
        assertEquals(2, client.getQueryData<Int>(queryKeyOf("key", 2)))
    }

    @Test
    fun TQ_queryClient_29_setQueriesDataCreatesNoQuery() = runTest {
        val client = testClient()
        val result = client.setQueriesData<String>(QueryFilters(queryKey = queryKeyOf("key"))) { "data" }
        assertTrue(result.isEmpty())
        assertNull(client.getQueryData<String>(queryKeyOf("key")))
    }

    @Test
    fun TQ_queryClient_38_ensureQueryDataRevalidatesStaleDataInTheBackground() = runTest {
        val client = testClient()
        val k = queryKeyOf("client", 38, "id")
        client.setQueryData<String>(k) { "old" }
        val options = QueryOptions(k) { delay(10); "new" }
        assertEquals("old", client.ensureQueryData(options, revalidateIfStale = true))
        advance(20)
        assertEquals("new", client.ensureQueryData(options, revalidateIfStale = true))
    }

    private fun infinite(k: QueryKey, queryFn: suspend (PageContext<Int>) -> String) =
        InfiniteQueryOptions(queryKey = k, initialPageParam = 1, getNextPageParam = { _: String, _, _, _ -> null }, queryFn = queryFn)

    @Test
    fun TQ_queryClient_45_ensureInfiniteQueryDataReturnsCachedData() = runTest {
        val client = testClient()
        val k = queryKeyOf("client", 45, "id")
        client.setQueryData<InfiniteData<String, Int>>(k) { InfiniteData(listOf("bar"), listOf(0)) }
        assertEquals(InfiniteData(listOf("bar"), listOf(0)), client.ensureInfiniteQueryData(infinite(k) { "data" }))
    }

    @Test
    fun TQ_queryClient_46_ensureInfiniteQueryDataFetchesWhenMissing() = runTest {
        val client = testClient()
        val k = queryKeyOf("client", 46, "id")
        assertEquals(InfiniteData(listOf("data"), listOf(1)), client.ensureInfiniteQueryData(infinite(k) { "data" }))
    }

    @Test
    fun TQ_queryClient_47_ensureInfiniteQueryDataRevalidatesStaleDataInTheBackground() = runTest {
        val client = testClient()
        val k = queryKeyOf("client", 47, "id")
        client.setQueryData<InfiniteData<String, Int>>(k) { InfiniteData(listOf("old"), listOf(0)) }
        val options = infinite(k) { delay(10); "new" }
        assertEquals(InfiniteData(listOf("old"), listOf(0)), client.ensureInfiniteQueryData(options, revalidateIfStale = true))
        advance(20)
        assertEquals(InfiniteData(listOf("new"), listOf(0)), client.ensureInfiniteQueryData(options, revalidateIfStale = true))
    }

    @Test
    fun TQ_queryClient_50_getQueriesDataReturnsEveryMatch() = runTest {
        val client = testClient()
        val k1 = queryKeyOf("client", 50, "a")
        val k2 = queryKeyOf("client", 50, "b")
        client.setQueryData<Int>(k1 + 1) { 1 }
        client.setQueryData<Int>(k1 + 2) { 2 }
        client.setQueryData<Int>(k2 + 2) { 2 }
        assertEquals(listOf<Pair<QueryKey, Any?>>((k1 + 1) to 1, (k1 + 2) to 2), client.getQueriesData(QueryFilters(queryKey = k1)))
    }

    @Test
    fun TQ_queryClient_51_getQueriesDataIsEmptyWithoutMatches() = runTest {
        assertTrue(testClient().getQueriesData(QueryFilters(queryKey = key)).isEmpty())
    }

    @Test
    fun TQ_queryClient_52_getQueriesDataAcceptsFilters() = runTest {
        val client = testClient()
        client.setQueryData<Int>(queryKeyOf("key", 1)) { 1 }
        client.setQueryData<Int>(queryKeyOf("key", 2)) { 2 }
        val query1 = client.queryCache.find(QueryFilters(queryKey = queryKeyOf("key", 1)))
        assertEquals(listOf<Pair<QueryKey, Any?>>(queryKeyOf("key", 1) to 1), client.getQueriesData(QueryFilters(predicate = { it === query1 })))
    }

    private fun paged(k: QueryKey, pages: Int?, counter: IntArray? = null) = InfiniteQueryOptions<String, Int>(
        queryKey = k,
        initialPageParam = 10,
        getNextPageParam = { _, _, last, _ ->
            if (counter != null) {
                counter[0]++
                if (last >= 20) null else last + 5
            } else {
                last + 5
            }
        },
        pages = pages,
    ) { "${it.pageParam}" }

    @Test
    fun TQ_queryClient_99_prefetchInfiniteQueryCachesTheFirstPage() = runTest {
        val client = testClient()
        val k = queryKeyOf("client", 99)
        client.prefetchInfiniteQuery(InfiniteQueryOptions<Int, Int>(k, 10, { _, _, _, _ -> null }) { it.pageParam })
        assertEquals(InfiniteData(listOf(10), listOf(10)), client.getQueryData<InfiniteData<Int, Int>>(k))
    }

    @Test
    fun TQ_queryClient_100_prefetchInfiniteQueryLoadsSeveralPages() = runTest {
        val client = testClient()
        val k = queryKeyOf("client", 100)
        client.prefetchInfiniteQuery(paged(k, pages = 3))
        assertEquals(InfiniteData(listOf("10", "15", "20"), listOf(10, 15, 20)), client.getQueryData<InfiniteData<String, Int>>(k))
    }

    @Test
    fun TQ_queryClient_101_prefetchStopsWhenGetNextPageParamGivesNull() = runTest {
        val client = testClient()
        val k = queryKeyOf("client", 101)
        val count = intArrayOf(0)
        client.prefetchInfiniteQuery(paged(k, pages = 5, counter = count))
        assertEquals(InfiniteData(listOf("10", "15", "20"), listOf(10, 15, 20)), client.getQueryData<InfiniteData<String, Int>>(k))
        assertEquals(3, count[0])
    }

    @Test
    fun TQ_queryClient_104_fetchInfiniteQueryLoadsSeveralPages() = runTest {
        val client = testClient()
        val k = queryKeyOf("client", 104)
        runCatching { client.fetchInfiniteQuery(paged(k, pages = 3)) }
        assertEquals(InfiniteData(listOf("10", "15", "20"), listOf(10, 15, 20)), client.getQueryData<InfiniteData<String, Int>>(k))
    }

    @Test
    fun TQ_queryClient_105_fetchInfiniteQueryStopsWhenGetNextPageParamGivesNull() = runTest {
        val client = testClient()
        val k = queryKeyOf("client", 105)
        val count = intArrayOf(0)
        runCatching { client.fetchInfiniteQuery(paged(k, pages = 5, counter = count)) }
        assertEquals(InfiniteData(listOf("10", "15", "20"), listOf(10, 15, 20)), client.getQueryData<InfiniteData<String, Int>>(k))
        assertEquals(3, count[0])
    }

    @Test
    fun TQ_queryClient_114_cancelWithoutRevertKeepsTheState() = runTest {
        val client = testClient()
        val k = queryKeyOf("client", 114)
        client.fetchQuery(QueryOptions(k) { "data" })
        launch { runCatching { client.fetchQuery(QueryOptions(k) { delay(1000); "data2" }) } }
        advance(10)
        client.cancelQueries(QueryFilters(queryKey = k), revert = false)
        val state = client.getQueryState<String>(k)!!
        // TanStack leaves status `error` with a CancelledError; D30 keeps no CancelledError, so the state stays success.
        assertEquals(QueryStatus.Success, state.status)
        assertEquals(FetchStatus.Idle, state.fetchStatus)
        assertNull(state.error)
    }

    @Test
    fun TQ_queryClient_144_resetNotifiesListeners() = runTest {
        val client = testClient()
        val k = queryKeyOf("client", 144)
        client.fetchQuery(QueryOptions(k) { "data" })
        val events = mutableListOf<QueryCacheEvent>()
        client.queryCache.subscribe { events += it }
        client.resetQueries(QueryFilters(queryKey = k))
        val query = client.queryCache.find(QueryFilters(queryKey = k))!!
        assertEquals(QueryCacheEvent.Updated(query, QueryAction.SetState), events.first())
    }

    @Test
    fun TQ_queryClient_159_setMutationDefaultsReplacesTheEntryForTheSameKey() = runTest {
        val client = testClient()
        client.setMutationDefaults(key, MutationOptions<String, Unit, Unit>(mutationFn = { "data" }))
        client.setMutationDefaults(key, MutationOptions<Any?, Any?, Any?>(retry = RetryPolicy.Never))
        val defaults = client.getMutationDefaults(key)
        assertSame(RetryPolicy.Never, defaults.retry)
        assertNull(defaults.mutationFn)
    }

    @Test
    fun TQ_queryClient_160_getMutationDefaultsReturnsOnlyMatchingDefaults() = runTest {
        val client = testClient()
        val retry1 = RetryPolicy.times(1)
        val retry2 = RetryPolicy.times(2)
        client.setMutationDefaults(key1, MutationOptions<Any?, Any?, Any?>(retry = retry1))
        client.setMutationDefaults(key2, MutationOptions<Any?, Any?, Any?>(retry = retry2))
        assertSame(retry1, client.getMutationDefaults(key1).retry)
        assertSame(retry2, client.getMutationDefaults(key2).retry)
    }
}

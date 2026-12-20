package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotSame
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds

/** Ports of TanStack `queryCache.test.tsx` (commit 40991b1); `findAll` is [QueryClient.findQueries]. */
@OptIn(ExperimentalCoroutinesApi::class)
class TqQueryCacheTest {

    @Test
    fun TQ_queryCache_9_filtersMatchCorrectly() = runTest {
        val client = testClient()
        val key1 = queryKeyOf("cache", 1)
        val key2 = queryKeyOf("cache", 2)
        val mapKey = queryKeyOf(mapOf("a" to "a", "b" to "b"))
        val postsKey = queryKeyOf("posts", 1)
        for ((k, v) in listOf(key1 to "data1", key2 to "data2", mapKey to "data3", postsKey to "data4")) {
            launch { client.fetchQuery(QueryOptions(k) { delay(100); v }) }
        }
        advance(100)
        client.invalidateQueries(QueryFilters(queryKey = key2))
        fun one(k: QueryKey) = client.findQueries(QueryFilters(queryKey = k, exact = true)).single()
        val q1 = one(key1)
        val q2 = one(key2)
        val q3 = one(mapKey)
        val q4 = one(postsKey)
        fun find(f: QueryFilters) = client.findQueries(f)

        assertEquals(listOf(q1), find(QueryFilters(queryKey = key1)))
        assertEquals(emptyList(), find(QueryFilters(queryKey = queryKeyOf(key1))))
        assertEquals(listOf(q1, q2, q3, q4), find(QueryFilters()))
        assertEquals(listOf(q1), find(QueryFilters(queryKey = key1, type = QueryTypeFilter.Inactive)))
        assertEquals(emptyList(), find(QueryFilters(queryKey = key1, type = QueryTypeFilter.Active)))
        assertEquals(emptyList(), find(QueryFilters(queryKey = key1, stale = true)))
        assertEquals(listOf(q1), find(QueryFilters(queryKey = key1, stale = false)))
        assertEquals(emptyList(), find(QueryFilters(queryKey = key1, stale = false, type = QueryTypeFilter.Active)))
        assertEquals(listOf(q1), find(QueryFilters(queryKey = key1, stale = false, type = QueryTypeFilter.Inactive)))
        assertEquals(listOf(q1), find(QueryFilters(queryKey = key1, stale = false, type = QueryTypeFilter.Inactive, exact = true)))

        assertEquals(listOf(q2), find(QueryFilters(queryKey = key2)))
        assertEquals(listOf(q2), find(QueryFilters(queryKey = key2, stale = true)))
        assertEquals(emptyList(), find(QueryFilters(queryKey = key2, stale = false)))
        assertEquals(listOf(q3), find(QueryFilters(queryKey = queryKeyOf(mapOf("b" to "b")))))
        assertEquals(listOf(q3), find(QueryFilters(queryKey = queryKeyOf(mapOf("a" to "a")))))
        assertEquals(emptyList(), find(QueryFilters(queryKey = queryKeyOf(mapOf("a" to "a")), exact = true)))
        assertEquals(listOf(q3), find(QueryFilters(queryKey = mapKey, exact = true)))
        assertEquals(listOf(q3), find(QueryFilters(queryKey = mapKey)))
        assertEquals(emptyList(), find(QueryFilters(queryKey = queryKeyOf(mapOf("a" to "a", "b" to "b", "c" to "c")))))
        assertEquals(listOf(q3), find(QueryFilters(queryKey = queryKeyOf(mapOf("a" to "a")), stale = false)))
        assertEquals(emptyList(), find(QueryFilters(queryKey = queryKeyOf(mapOf("a" to "a")), stale = true)))
        assertEquals(emptyList(), find(QueryFilters(queryKey = queryKeyOf(mapOf("a" to "a")), type = QueryTypeFilter.Active)))
        assertEquals(listOf(q3), find(QueryFilters(queryKey = queryKeyOf(mapOf("a" to "a")), type = QueryTypeFilter.Inactive)))
        assertEquals(listOf(q3), find(QueryFilters(predicate = { it === q3 })))
        assertEquals(listOf(q4), find(QueryFilters(queryKey = queryKeyOf("posts"))))

        assertEquals(listOf(q1, q2, q3, q4), find(QueryFilters(fetchStatus = FetchStatus.Idle)))
        assertEquals(listOf(q2), find(QueryFilters(queryKey = key2, fetchStatus = null)))

        val fetchingKey = queryKeyOf("fetching")
        launch { client.fetchQuery(QueryOptions(fetchingKey) { delay(20); "dataFetching" }) }
        runCurrent()
        assertEquals(listOf(one(fetchingKey)), find(QueryFilters(fetchStatus = FetchStatus.Fetching)))
        advance(20)
        assertEquals(emptyList(), find(QueryFilters(fetchStatus = FetchStatus.Fetching)))
    }

    @Test
    fun TQ_queryCache_15_removingAnOldInstanceKeepsTheReplacement() = runTest {
        val client = testClient()
        val key = queryKeyOf("cache")
        val stale = client.buildQuery(client.resolve(QueryOptions<String>(key)))
        client.queryCache.remove(stale)
        val current = client.buildQuery(client.resolve(QueryOptions<String>(key)))
        assertNotSame(stale, current)
        client.queryCache.remove(stale)
        assertSame(current, client.findQueries().single())
    }

    // ---- Wave 2 ----

    @Test
    fun TQ_queryCache_13_queryHashIsComputedFromTheKey() = runTest {
        val client = testClient()
        val key = queryKeyOf("cache", mapOf("b" to 2, "a" to 1))
        client.setQueryData<String>(key) { "data" }
        assertEquals(hashQueryKey(key), client.findQueries().single().queryHash)
    }

    // ---- Wave 3: QueryCache API, events and callbacks ----

    private fun QueryClient.recordEvents(): MutableList<QueryCacheEvent> {
        val events = mutableListOf<QueryCacheEvent>()
        queryCache.subscribe { events += it }
        return events
    }

    @Test
    fun TQ_queryCache_1_addedEventCarriesTheQuery() = runTest {
        val client = testClient()
        val k = queryKeyOf("qc", 1)
        val events = client.recordEvents()
        client.setQueryData<String>(k) { "foo" }
        assertEquals(QueryCacheEvent.Added(client.queryCache.find(QueryFilters(queryKey = k))!!), events.first())
    }

    @Test
    fun TQ_queryCache_2_listenersHearANewQuery() = runTest {
        val client = testClient()
        val k = queryKeyOf("qc", 2)
        val events = client.recordEvents()
        launch { client.prefetchQuery(QueryOptions(k) { delay(100); "data" }) }
        advance(100)
        assertEquals(QueryCacheEvent.Added(client.queryCache.find(QueryFilters(queryKey = k))!!), events.first())
    }

    @Test
    fun TQ_queryCache_3_eventsUpToTheQueryTurningStale() = runTest {
        val client = testClient()
        val k = queryKeyOf("qc", 3)
        val events = client.recordEvents()
        val observer = QueryObserver(client, QueryOptions(k, staleTime = StaleTime(10.milliseconds)) { "data" })
        observer.subscribe()
        advance(11)
        assertEquals(
            listOf(
                "Added", // 1. query added: pending
                "ObserverResultsUpdated", // 2. observer result: pending
                "ObserverAdded", // 3. observer added
                "ObserverResultsUpdated", // 4. observer result: fetching
                "Updated", // 5. query: fetching
                "ObserverResultsUpdated", // 6. observer result: success
                "Updated", // 7. query: success
                "ObserverResultsUpdated", // 8. observer result: stale
            ),
            events.map { it::class.simpleName },
        )
        val cached = client.queryCache.find(QueryFilters(queryKey = k))
        assertTrue(events.all { it.query === cached })
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryCache_4_eventCarriesTheQueryOfAFetch() = runTest {
        val client = testClient()
        val k = queryKeyOf("qc", 4)
        val events = client.recordEvents()
        launch { client.prefetchQuery(QueryOptions(k) { delay(100); "data" }) }
        advance(100)
        val first = events.first()
        assertTrue(first is QueryCacheEvent.Added)
        assertSame(client.queryCache.find(QueryFilters(queryKey = k)), first.query)
    }

    @Test
    fun TQ_queryCache_5_addedEventForAQueryWithInitialData() = runTest {
        val client = testClient()
        val k = queryKeyOf("qc", 5)
        val events = client.recordEvents()
        launch { client.prefetchQuery(QueryOptions(k, initialData = "initial") { delay(100); "data" }) }
        advance(100)
        assertEquals(QueryCacheEvent.Added(client.queryCache.find(QueryFilters(queryKey = k))!!), events.first())
    }

    @Test
    fun TQ_queryCache_6_listenerCanLimitTheCacheSize() = runTest {
        val cache = QueryCache()
        cache.subscribe { event ->
            if (event is QueryCacheEvent.Added && cache.getAll().size > 2) {
                cache.findAll(QueryFilters(type = QueryTypeFilter.Inactive, predicate = { it !== event.query })).forEach(cache::remove)
            }
        }
        val client = testClient(queryCache = cache)
        for (i in 1..3) {
            launch { runCatching { client.fetchQuery(QueryOptions(queryKeyOf("qc", 6, i)) { delay(100); "data$i" }) } }
            runCurrent()
            if (i < 3) assertEquals(i, cache.findAll().size)
        }
        advance(100)
        assertEquals(listOf("data3"), cache.findAll().map { it.state.value.data })
    }

    @Test
    fun TQ_queryCache_7_findMatchesTheExactKey() = runTest {
        val client = testClient()
        val k = queryKeyOf("qc", 7)
        launch { client.prefetchQuery(QueryOptions(k) { delay(100); "data1" }) }
        advance(100)
        assertEquals("data1", client.queryCache.find(QueryFilters(queryKey = k))!!.state.value.data)
        assertNull(client.queryCache.find(QueryFilters(queryKey = queryKeyOf("qc"))))
    }

    @Test
    fun TQ_queryCache_8_findWithExactFalseMatchesAPrefix() = runTest {
        val client = testClient()
        val k = queryKeyOf("qc", 8)
        launch { client.prefetchQuery(QueryOptions(k) { delay(100); "data1" }) }
        advance(100)
        assertEquals("data1", client.queryCache.find(QueryFilters(queryKey = k, exact = false))!!.state.value.data)
        assertEquals("data1", client.queryCache.find(QueryFilters(queryKey = queryKeyOf("qc"), exact = false))!!.state.value.data)
    }

    @Test
    fun TQ_queryCache_11_cacheOnErrorAndOnSettledRunOnAnError() = runTest {
        val calls = mutableListOf<Triple<String, Any?, Query<*>>>()
        val cache = QueryCache(
            onSuccess = { data, q -> calls += Triple("success", data, q) },
            onError = { e, q -> calls += Triple("error", e, q) },
            onSettled = { data, e, q -> calls += Triple("settled", data to e, q) },
        )
        val client = testClient(queryCache = cache)
        val k = queryKeyOf("qc", 11)
        val error = Boom("error")
        assertFailsWith<Boom> { client.fetchQuery(QueryOptions<String>(k) { delay(100); throw error }) }
        val q = cache.find(QueryFilters(queryKey = k))!!
        assertEquals<List<Any?>>(listOf(Triple("error", error, q), Triple("settled", null to error, q)), calls)
    }

    @Test
    fun TQ_queryCache_12_cacheOnSuccessAndOnSettledRunOnSuccess() = runTest {
        val calls = mutableListOf<Triple<String, Any?, Query<*>>>()
        val cache = QueryCache(
            onSuccess = { data, q -> calls += Triple("success", data, q) },
            onError = { e, q -> calls += Triple("error", e, q) },
            onSettled = { data, e, q -> calls += Triple("settled", data to e, q) },
        )
        val client = testClient(queryCache = cache)
        val k = queryKeyOf("qc", 12)
        client.fetchQuery(QueryOptions(k) { delay(100); mapOf("data" to 5) })
        val q = cache.find(QueryFilters(queryKey = k))!!
        assertEquals<List<Any?>>(listOf(Triple("success", mapOf("data" to 5), q), Triple("settled", mapOf("data" to 5) to null, q)), calls)
    }

    @Test
    fun TQ_queryCache_14_buildUsesAGivenQueryHash() = runTest {
        val client = testClient()
        val k = queryKeyOf("qc", 14)
        assertEquals(hashQueryKey(k), client.queryCache.build(QueryOptions<String>(k)).queryHash)
        val custom = client.queryCache.build(QueryOptions<String>(queryKeyOf("qc", "14b"), queryHash = "custom-hash"))
        assertEquals("custom-hash", custom.queryHash)
        assertSame(custom, client.queryCache.get("custom-hash"))
    }
}

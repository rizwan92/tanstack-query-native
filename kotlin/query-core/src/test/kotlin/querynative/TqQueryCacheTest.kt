package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotSame
import kotlin.test.assertSame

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
        client.removeQuery(stale)
        val current = client.buildQuery(client.resolve(QueryOptions<String>(key)))
        assertNotSame(stale, current)
        client.removeQuery(stale)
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
}

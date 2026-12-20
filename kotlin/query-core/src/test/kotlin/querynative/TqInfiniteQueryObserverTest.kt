package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Ports of TanStack `infiniteQueryObserver.test.tsx` (commit 40991b1). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqInfiniteQueryObserverTest {

    private val key = queryKeyOf("infinite-observer")

    /** True when [expected] appears in [calls] in this order (other calls may sit in between). */
    private fun containsInOrder(calls: List<String>, expected: List<String>): Boolean {
        var i = 0
        for (c in calls) if (i < expected.size && c == expected[i]) i++
        return i == expected.size
    }

    /**
     * TanStack's exact call sequence depends on when its observer computes `hasNextPage`; ours computes it on every
     * result. We check what the test is about: the functions always get the current page params, also on refetch.
     */
    @Test
    fun TQ_infiniteQueryObserver_3_paramFunctionsGetCurrentPageParams() = runTest {
        val client = testClient()
        val calls = mutableListOf<String>()
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<String, Int>(
                queryKey = key,
                initialPageParam = 1,
                getNextPageParam = { _, _, last, all -> calls += "next$last|${all.joinToString(",")}"; last + 1 },
                getPreviousPageParam = { _, _, first, all -> calls += "prev$first|${all.joinToString(",")}"; first - 1 },
            ) { ctx -> delay(10); ctx.pageParam.toString() },
        )
        observer.fetchNextPageAsync()
        observer.fetchPreviousPageAsync()
        assertEquals(listOf("0", "1"), observer.result.value.pages)
        assertTrue(containsInOrder(calls, listOf("next1|1", "prev1|1", "next1|0,1", "prev0|0,1")), calls.toString())

        calls.clear()
        observer.refetch()
        advance(20)
        assertTrue(containsInOrder(calls, listOf("next0|0")), calls.toString())
        assertTrue(calls.all { it in setOf("next0|0", "next1|0,1", "prev0|0,1") }, calls.toString())
    }

    @Test
    fun TQ_infiniteQueryObserver_4_paramFunctionsAreNotCalledForEmptyPages() = runTest {
        val client = testClient()
        var next = 0
        var previous = 0
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<String, Int>(
                queryKey = key,
                initialPageParam = 1,
                getNextPageParam = { _, _, last, _ -> next++; last + 1 },
                getPreviousPageParam = { _, _, first, _ -> previous++; first - 1 },
            ) { ctx -> delay(10); ctx.pageParam.toString() },
        )
        observer.subscribe()
        next = 0
        previous = 0
        client.writeQueryData(key, InfiniteData(emptyList<String>(), emptyList<Int>()))
        assertEquals(0, next)
        assertEquals(0, previous)
        assertTrue(observer.result.value.pages.isEmpty())
    }

    // ---- Wave 2 ----

    /** `select` on infinite queries is not in v0.1 (D16); the meta part is ported. */
    @Test
    fun TQ_infiniteQueryObserver_2_metaIsPassedToTheQueryFn() = runTest {
        val client = testClient()
        val meta = mapOf("it" to "works")
        var seen: QueryMeta? = null
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<Int, Int>(key, initialPageParam = 1, getNextPageParam = { _, _, _, _ -> 2 }, meta = meta) {
                seen = it.meta
                delay(10)
                1
            },
        )
        observer.subscribe()
        runCurrent()
        advance(10)
        observer.unsubscribe()
        assertEquals(InfiniteData(listOf(1), listOf(1)), observer.result.value.data)
        assertEquals(meta, seen)
    }

    @Test
    fun TQ_infiniteQueryObserver_7_getOptimisticResultGivesTheInitialInfiniteState() = runTest {
        val client = testClient()
        val k = queryKeyOf("infinite-observer", 7)
        val options = InfiniteQueryOptions<Int, Int>(k, 1, { _, _, _, _ -> 2 }) { delay(10); 1 }
        val observer = InfiniteQueryObserver(client, options)
        val result = observer.getOptimisticResult(options.copy(throwOnError = true, refetchOnReconnect = RefetchMode.Never))
        assertNull(result.data)
        assertFalse(result.hasNextPage)
        assertFalse(result.hasPreviousPage)
        assertFalse(result.isFetchingNextPage)
        assertFalse(result.isFetchingPreviousPage)
        assertFalse(result.isError)
        assertFalse(result.isRefetching)
        // TanStack's test passes options without `_optimisticResults`, so it sees isFetching = false. Here the
        // optimistic result always shows the fetch that subscribing starts (W3-13).
        assertTrue(result.isFetching)
    }

    @Test
    fun TQ_infiniteQueryObserver_8_fetchOptimisticUsesTheGivenInfiniteOptionsAfterTheQueryIsRecreated() = runTest {
        val client = testClient()
        val k = queryKeyOf("infinite-observer", 8)
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<String, Int>(k, 0, { _, all, _, _ -> all.size }, staleTime = StaleTime.Infinite) { delay(10); "page-${it.pageParam}" },
        )
        observer.subscribe()
        advance(10)
        client.removeQueries(QueryFilters(queryKey = k))
        client.queryCache.build(QueryOptions(k) { delay(10); "recreated-page" })
        val pending = async { observer.fetchOptimistic(observer.options) }
        advance(10)
        assertEquals(InfiniteData(listOf("page-0"), listOf(0)), pending.await().data)
        observer.unsubscribe()
    }
}

package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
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
}

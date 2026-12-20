package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** SPEC §6, B33–B37. */
@OptIn(ExperimentalCoroutinesApi::class)
class InfiniteQueryTest {

    /** A paged server: page n holds "p<n>" plus a version; pages exist from [first] to [last]. */
    private class PagedApi(var first: Int = -2, var last: Int = 3) {
        var calls = 0
        var version = 1
        val requested = mutableListOf<Int>()

        suspend fun page(n: Int): String {
            calls++
            requested += n
            delay(10)
            return "p$n.v$version"
        }
    }

    private fun options(api: PagedApi, maxPages: Int? = null) = InfiniteQueryOptions<String, Int>(
        queryKey = queryKeyOf("feed"),
        initialPageParam = 0,
        getNextPageParam = { _, _, lastParam, _ -> if (lastParam < api.last) lastParam + 1 else null },
        getPreviousPageParam = { _, _, firstParam, _ -> if (firstParam > api.first) firstParam - 1 else null },
        maxPages = maxPages,
    ) { ctx -> api.page(ctx.pageParam) }

    private fun TestScope.loaded(observer: InfiniteQueryObserver<String, Int>) {
        observer.subscribe()
        advance(10)
    }

    @Test
    fun B33_firstFetchLoadsOnePageWithInitialParam() = runTest {
        val client = testClient()
        val observer = InfiniteQueryObserver(client, options(PagedApi()))
        observer.subscribe()
        assertTrue(observer.result.value.isLoading)
        advance(10)
        with(observer.result.value) {
            assertEquals(listOf("p0.v1"), pages)
            assertEquals(listOf(0), data!!.pageParams)
            assertTrue(hasNextPage)
            assertTrue(hasPreviousPage)
        }
    }

    @Test
    fun B34_fetchNextAppendsAndPreviousPrepends() = runTest {
        val client = testClient()
        val api = PagedApi(first = -1, last = 2)
        val observer = InfiniteQueryObserver(client, options(api))
        loaded(observer)

        observer.result.value.fetchNextPage()
        runCurrent()
        assertTrue(observer.result.value.isFetchingNextPage)
        assertFalse(observer.result.value.isRefetching)
        advance(10)
        observer.fetchNextPageAsync()
        assertEquals(listOf("p0.v1", "p1.v1", "p2.v1"), observer.result.value.pages)
        assertFalse(observer.result.value.hasNextPage)

        observer.result.value.fetchPreviousPage()
        runCurrent()
        assertTrue(observer.result.value.isFetchingPreviousPage)
        advance(10)
        with(observer.result.value) {
            assertEquals(listOf("p-1.v1", "p0.v1", "p1.v1", "p2.v1"), pages)
            assertEquals(listOf(-1, 0, 1, 2), data!!.pageParams)
            assertFalse(hasPreviousPage)
        }
    }

    @Test
    fun B35_refetchReloadsEveryPageInOrder() = runTest {
        val client = testClient()
        val api = PagedApi()
        val observer = InfiniteQueryObserver(client, options(api))
        loaded(observer)
        observer.fetchNextPageAsync()
        observer.fetchNextPageAsync()
        api.requested.clear()
        api.version = 2

        observer.refetch()
        runCurrent()
        assertTrue(observer.result.value.isRefetching)
        advance(30)
        assertEquals(listOf(0, 1, 2), api.requested)
        assertEquals(listOf("p0.v2", "p1.v2", "p2.v2"), observer.result.value.pages)

        // A next param that becomes null stops the refetch early.
        api.requested.clear()
        api.last = 1
        launchInvalidate(client)
        advance(30)
        assertEquals(listOf(0, 1), api.requested)
        assertEquals(listOf(0, 1), observer.result.value.data!!.pageParams)
    }

    private fun TestScope.launchInvalidate(client: QueryClient) {
        backgroundScope.launch { client.invalidateQueries(queryKeyOf("feed")) }
        runCurrent()
    }

    @Test
    fun B36_maxPagesDropsFromTheOtherEnd() = runTest {
        val client = testClient()
        val observer = InfiniteQueryObserver(client, options(PagedApi(), maxPages = 2))
        loaded(observer)
        observer.fetchNextPageAsync()
        observer.fetchNextPageAsync()
        assertEquals(listOf("p1.v1", "p2.v1"), observer.result.value.pages)
        assertEquals(listOf(1, 2), observer.result.value.data!!.pageParams)
        observer.fetchPreviousPageAsync()
        assertEquals(listOf("p0.v1", "p1.v1"), observer.result.value.pages)
    }

    @Test
    fun B37_fetchNextPageWhileFetchingIsIgnored() = runTest {
        val client = testClient()
        val api = PagedApi()
        val observer = InfiniteQueryObserver(client, options(api))
        loaded(observer)
        observer.fetchNextPage()
        observer.fetchNextPage()
        observer.fetchPreviousPage()
        advance(10)
        assertEquals(2, api.calls)
        assertEquals(listOf("p0.v1", "p1.v1"), observer.result.value.pages)

        // D29: before the first page exists, fetchNextPage() loads the first page; the second call is ignored (D12).
        val idle = InfiniteQueryObserver(client, options(api).copy(queryKey = queryKeyOf("idle"), enabled = false))
        idle.subscribe()
        idle.fetchNextPage()
        idle.fetchPreviousPage()
        advance(10)
        assertEquals(3, api.calls)
        assertEquals(listOf("p0.v1"), idle.result.value.pages)
    }
}

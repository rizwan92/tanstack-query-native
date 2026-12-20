package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds

/** Ports of TanStack `infiniteQueryBehavior.test.tsx` (commit 40991b1). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqInfiniteQueryBehaviorTest {

    private val key = queryKeyOf("infinite")

    @Test
    fun TQ_infiniteQueryBehavior_2_maxPagesLimitsPagesAndRefetch() = runTest {
        val client = testClient()
        val calls = mutableListOf<Pair<Int, FetchDirection>>()
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<Int, Int>(
                queryKey = key,
                initialPageParam = 1,
                getNextPageParam = { last, _, _, _ -> last + 1 },
                getPreviousPageParam = { first, _, _, _ -> first - 1 },
                maxPages = 2,
            ) { ctx -> calls += ctx.pageParam to ctx.direction; assertEquals(key, ctx.queryKey); ctx.pageParam },
        )
        observer.subscribe()
        runCurrent()
        fun data() = observer.result.value.data!!.let { it.pages to it.pageParams }
        assertFalse(observer.result.value.isFetching)
        assertEquals(listOf(1) to listOf(1), data())
        assertEquals(listOf(1 to FetchDirection.Forward), calls)

        calls.clear()
        observer.fetchNextPageAsync()
        assertEquals(listOf(2 to FetchDirection.Forward), calls)
        assertEquals(listOf(1, 2) to listOf(1, 2), data())

        calls.clear()
        observer.fetchPreviousPageAsync()
        assertEquals(listOf(0 to FetchDirection.Backward), calls)
        assertEquals(listOf(0, 1) to listOf(0, 1), data())

        calls.clear()
        observer.fetchPreviousPageAsync()
        assertEquals(listOf(-1 to FetchDirection.Backward), calls)
        assertEquals(listOf(-1, 0) to listOf(-1, 0), data())

        calls.clear()
        observer.fetchNextPageAsync()
        assertEquals(listOf(1 to FetchDirection.Forward), calls)
        assertEquals(listOf(0, 1), data().first)

        calls.clear()
        observer.refetch()
        runCurrent()
        assertEquals(listOf(0 to FetchDirection.Forward, 1 to FetchDirection.Forward), calls)
    }

    @Test
    fun TQ_infiniteQueryBehavior_4_cancelDuringRefetchStopsFurtherPages() = runTest {
        val client = testClient()
        val calls = mutableListOf<Int>()
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<Int, Int>(
                queryKey = key,
                initialPageParam = 1,
                getNextPageParam = { last, _, _, _ -> last + 1 },
                getPreviousPageParam = { first, _, _, _ -> first - 1 },
            ) { ctx -> calls += ctx.pageParam; delay(10); ctx.pageParam },
        )
        observer.subscribe()
        advance(10)
        observer.fetchNextPageAsync()
        assertEquals(listOf(1, 2), observer.result.value.pages)
        assertEquals(listOf(1, 2), calls)

        calls.clear()
        observer.refetch()
        runCurrent()
        assertTrue(observer.result.value.isFetching)
        assertFalse(observer.result.value.isError)
        client.cancelQueries(key)
        advance(100)
        with(observer.result.value) {
            assertFalse(isFetching)
            assertFalse(isError) // D30: a cancel reverts without an error
            assertNull(error)
            assertEquals(InfiniteData(listOf(1, 2), listOf(1, 2)), data)
        }
        assertEquals(listOf(1), calls) // the second page was never requested
    }

    private data class Response(val item: String, val nextToken: Int?)

    @Test
    fun TQ_infiniteQueryBehavior_6_pageErrorWithRetryRetriesOnlyThatPage() = runTest {
        val client = testClient()
        val fakeData = listOf(
            Response("item-1", 1),
            Response("item-2", 2),
            Response("item-3", 3),
            Response("item-4", null),
        )
        var errorCount = 0
        val requested = mutableListOf<Int>()
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<Response, Int>(
                queryKey = key,
                initialPageParam = 1,
                getNextPageParam = { last, _, _, _ -> last.nextToken },
                retry = RetryPolicy.times(5),
                retryDelay = RetryDelay.fixed(10.milliseconds),
                staleTime = StaleTime(0.milliseconds),
            ) { ctx ->
                val token = ctx.pageParam
                requested += token
                delay(10)
                if (token == 2 && errorCount < 3) {
                    errorCount++
                    throw Boom("429")
                }
                fakeData[token]
            },
        )
        assertEquals(listOf(1), observer.fetchNextPageAsync().data!!.pageParams)
        assertEquals(listOf(1, 2), observer.fetchNextPageAsync().data!!.pageParams)
        assertEquals(listOf(1, 2, 3), observer.fetchNextPageAsync().data!!.pageParams)
        errorCount = 0
        assertEquals(listOf(1, 2, 3), observer.fetchNextPageAsync().data!!.pageParams)

        // A full refetch whose second page fails retries from that page, not from page one.
        requested.clear()
        errorCount = 0
        observer.refetch()
        advance(200)
        assertEquals(listOf(1, 2, 2, 2, 2, 3), requested)
        assertEquals(listOf(1, 2, 3), client.getQueryState<InfiniteData<Response, Int>>(key)!!.data!!.pageParams)
    }

    @Test
    fun TQ_infiniteQueryBehavior_7_nullInitialPageParamStillFetches() = runTest {
        val client = testClient()
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<String, String?>(
                queryKey = key,
                initialPageParam = null,
                getNextPageParam = { _, _, _, _ -> null },
            ) { "data" },
        )
        observer.subscribe()
        runCurrent()
        assertFalse(observer.result.value.isFetching)
        assertEquals(InfiniteData(listOf("data"), listOf<String?>(null)), observer.result.value.data)
    }

    @Test
    fun TQ_infiniteQueryBehavior_8_refetchKeepsANullFirstPageParam() = runTest {
        val client = testClient()
        val pageParams = mutableListOf<String?>()
        fun options(initial: String?) = InfiniteQueryOptions<String, String?>(
            queryKey = key,
            initialPageParam = initial,
            getNextPageParam = { _, _, _, _ -> null },
        ) { ctx -> pageParams += ctx.pageParam; ctx.pageParam.toString() }
        client.fetchInfiniteQuery(options(null))
        client.fetchInfiniteQuery(options("replacement"))
        assertEquals(listOf<String?>(null, null), pageParams)
    }

    @Test
    fun TQ_infiniteQueryBehavior_9_noNextPageWhenGetNextPageParamGivesNull() = runTest {
        val client = testClient()
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<Int, Int>(
                queryKey = key,
                initialPageParam = 1,
                getNextPageParam = { last, _, _, _ -> if (last == 1) null else last + 1 },
            ) { ctx -> delay(0); ctx.pageParam },
        )
        observer.subscribe()
        runCurrent()
        assertEquals(InfiniteData(listOf(1), listOf(1)), observer.result.value.data)
        observer.fetchNextPageAsync()
        assertFalse(observer.result.value.isFetching)
        assertEquals(InfiniteData(listOf(1), listOf(1)), observer.result.value.data)
    }
}

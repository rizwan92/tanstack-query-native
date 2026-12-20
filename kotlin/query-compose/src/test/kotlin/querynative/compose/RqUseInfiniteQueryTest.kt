package querynative.compose

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.createComposeRule
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import querynative.FetchStatus
import querynative.InfiniteData
import querynative.InfiniteQueryOptions
import querynative.InfiniteQueryResult
import querynative.PageContext
import querynative.QueryStatus
import querynative.queryKeyOf
import querynative.skipToken
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class RqUseInfiniteQueryTest {
    @get:Rule
    val rule = createComposeRule()

    private val env = TestEnv(rule)
    private val key = queryKeyOf("infinite")

    private fun numbers(
        initialPageParam: Int = 0,
        withPrevious: Boolean = false,
        cancelOnUnsubscribe: Boolean? = null,
        getNextPageParam: (Int, List<Int>, Int, List<Int>) -> Int? = { last, _, _, _ -> last + 1 },
        fetch: suspend (Int) -> Int = { delay(10); it },
    ) = InfiniteQueryOptions<Int, Int>(
        queryKey = key,
        initialPageParam = initialPageParam,
        getNextPageParam = getNextPageParam,
        getPreviousPageParam = if (withPrevious) { first, _, _, _ -> first - 1 } else null,
        cancelOnUnsubscribe = cancelOnUnsubscribe,
    ) { ctx -> fetch(ctx.pageParam) }

    // TanStack: should return the correct states for a successful query
    @Test
    fun RQ_useInfiniteQuery_1_rendersPendingThenSuccessWithOnePage() {
        val client = env.client()
        val states = mutableListOf<InfiniteQueryResult<Int, Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                val result by rememberInfiniteQuery(numbers())
                Record(states, result)
            }
        }
        env.advance(11)

        assertEquals(2, states.size)
        with(states[0]) {
            assertNull(data)
            assertEquals(0L, query.dataUpdatedAt)
            assertNull(error)
            assertEquals(0L, query.errorUpdatedAt)
            assertEquals(0, query.failureCount)
            assertNull(query.failureReason)
            assertFalse(hasNextPage)
            assertFalse(hasPreviousPage)
            assertFalse(isError)
            assertFalse(query.isFetched)
            assertFalse(query.isFetchedAfterMount)
            assertTrue(isFetching)
            assertFalse(query.isPaused)
            assertFalse(isFetchNextPageError)
            assertFalse(isFetchingNextPage)
            assertFalse(isFetchPreviousPageError)
            assertFalse(isFetchingPreviousPage)
            assertTrue(isLoading)
            assertTrue(isPending)
            assertFalse(query.isPlaceholderData)
            assertFalse(isRefetching)
            assertTrue(query.isStale)
            assertFalse(isSuccess)
            assertTrue(query.isEnabled)
            assertEquals(QueryStatus.Pending, status)
            assertEquals(FetchStatus.Fetching, fetchStatus)
        }
        with(states[1]) {
            assertEquals(InfiniteData(listOf(0), listOf(0)), data)
            assertTrue(query.dataUpdatedAt > 0)
            assertNull(error)
            assertEquals(0L, query.errorUpdatedAt)
            assertEquals(0, query.failureCount)
            assertTrue(hasNextPage)
            assertFalse(hasPreviousPage)
            assertTrue(query.isFetched)
            assertTrue(query.isFetchedAfterMount)
            assertFalse(isFetching)
            assertFalse(isFetchingNextPage)
            assertFalse(isFetchingPreviousPage)
            assertFalse(isLoading)
            assertFalse(isPending)
            assertFalse(query.isPlaceholderData)
            assertFalse(isRefetching)
            assertTrue(query.isStale)
            assertTrue(isSuccess)
            assertEquals(QueryStatus.Success, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
        }
    }

    // TanStack: should be able to fetch a previous page
    @Test
    fun RQ_useInfiniteQuery_7_fetchesPreviousPage() {
        val client = env.client()
        val states = mutableListOf<InfiniteQueryResult<Int, Int>>()
        lateinit var latest: InfiniteQueryResult<Int, Int>
        rule.setContent {
            QueryClientProvider(client) {
                val result by rememberInfiniteQuery(numbers(initialPageParam = 10, withPrevious = true))
                latest = result
                Record(states, result)
            }
        }
        env.advance(11)
        assertEquals(listOf(10), latest.pages)

        latest.fetchPreviousPage()
        env.advance(11)
        assertEquals(listOf(9, 10), latest.pages)

        // Same four frames as TanStack: pending, page 10, fetching previous, pages 9 and 10.
        assertEquals(4, states.size)
        with(states[0]) {
            assertNull(data)
            assertFalse(hasNextPage)
            assertFalse(hasPreviousPage)
            assertTrue(isFetching)
            assertFalse(isFetchingNextPage)
            assertFalse(isFetchingPreviousPage)
            assertFalse(isSuccess)
        }
        with(states[1]) {
            assertEquals(listOf(10), pages)
            assertTrue(hasNextPage)
            assertTrue(hasPreviousPage)
            assertFalse(isFetching)
            assertFalse(isFetchingPreviousPage)
            assertTrue(isSuccess)
        }
        with(states[2]) {
            assertEquals(listOf(10), pages)
            assertTrue(hasNextPage)
            assertTrue(hasPreviousPage)
            assertTrue(isFetching)
            assertFalse(isFetchingNextPage)
            assertTrue(isFetchingPreviousPage)
            assertTrue(isSuccess)
        }
        with(states[3]) {
            assertEquals(listOf(9, 10), pages)
            assertTrue(hasNextPage)
            assertTrue(hasPreviousPage)
            assertFalse(isFetching)
            assertFalse(isFetchingNextPage)
            assertFalse(isFetchingPreviousPage)
            assertTrue(isSuccess)
        }
    }

    // TanStack: should be able to refetch when providing page params automatically
    @Test
    fun RQ_useInfiniteQuery_8_refetchReloadsAllPagesAfterNextAndPrevious() {
        val client = env.client()
        val states = mutableListOf<InfiniteQueryResult<Int, Int>>()
        lateinit var latest: InfiniteQueryResult<Int, Int>
        rule.setContent {
            QueryClientProvider(client) {
                val result by rememberInfiniteQuery(numbers(initialPageParam = 10, withPrevious = true))
                latest = result
                Record(states, result)
            }
        }
        env.advance(11)
        assertEquals(listOf(10), latest.pages)

        latest.fetchNextPage()
        env.advance(11)
        assertEquals(listOf(10, 11), latest.pages)

        latest.fetchPreviousPage()
        env.advance(11)
        assertEquals(listOf(9, 10, 11), latest.pages)

        latest.refetch()
        env.advance(31)

        data class Frame(val pages: List<Int>, val fetching: Boolean, val next: Boolean, val previous: Boolean, val refetching: Boolean)
        val frames = states.map { Frame(it.pages, it.isFetching, it.isFetchingNextPage, it.isFetchingPreviousPage, it.isRefetching) }
        assertEquals(
            listOf(
                Frame(emptyList(), fetching = true, next = false, previous = false, refetching = false),
                Frame(listOf(10), fetching = false, next = false, previous = false, refetching = false),
                Frame(listOf(10), fetching = true, next = true, previous = false, refetching = false),
                Frame(listOf(10, 11), fetching = false, next = false, previous = false, refetching = false),
                Frame(listOf(10, 11), fetching = true, next = false, previous = true, refetching = false),
                Frame(listOf(9, 10, 11), fetching = false, next = false, previous = false, refetching = false),
                Frame(listOf(9, 10, 11), fetching = true, next = false, previous = false, refetching = true),
                Frame(listOf(9, 10, 11), fetching = false, next = false, previous = false, refetching = false),
            ),
            frames,
        )
    }

    // TanStack: should stop fetching additional pages when the component is unmounted and AbortSignal is consumed
    @Test
    fun RQ_useInfiniteQuery_16_leavingMidRefetchStopsFurtherPages() {
        val client = env.client()
        var fetches = 0
        val initial = InfiniteData(listOf(1, 2, 3, 4), listOf(0, 1, 2, 3))
        // initialData on an infinite query: written to the cache before the first frame (now = stale, as in TanStack).
        client.writeQueryData(key, initial)
        // Native cancels a fetch on leave only with cancelOnUnsubscribe (D20); TanStack does it when the signal is read.
        val options = numbers(
            cancelOnUnsubscribe = true,
            getNextPageParam = { _, all, _, _ -> if (all.size == 4) null else all.size },
            fetch = { delay(50); fetches++; it * 10 },
        )
        var show by mutableStateOf(true)
        rule.setContent {
            QueryClientProvider(client) {
                if (show) rememberInfiniteQuery(options)
            }
        }
        env.advance(75)
        show = false
        env.settle()
        env.advance(50)

        // TanStack counts 2: its sleep ignores the abort, so the second page still resolves. A cancelled coroutine
        // stops inside delay, so only the first page completes here; either way no further page is requested.
        assertEquals(1, fetches)
        val state = client.queryState(key)!!
        assertEquals(initial, state.data)
        assertEquals(QueryStatus.Success, state.status)
        assertNull(state.error)
    }

    // TanStack: should only refetch the first page when initialData is provided
    @Test
    fun RQ_useInfiniteQuery_18_initialDataRefetchesFirstPageThenFetchesNext() {
        val client = env.client()
        // initialData: written to the cache before the first frame (InfiniteQueryOptions has no initialData).
        client.writeQueryData(key, InfiniteData(listOf(1), listOf(1)))
        val states = mutableListOf<InfiniteQueryResult<Int, Int>>()
        lateinit var latest: InfiniteQueryResult<Int, Int>
        rule.setContent {
            QueryClientProvider(client) {
                val result by rememberInfiniteQuery(numbers(initialPageParam = 0))
                latest = result
                Record(states, result)
            }
        }
        env.advance(11)
        latest.fetchNextPage()
        env.advance(11)

        data class Frame(val pages: List<Int>, val hasNext: Boolean, val fetching: Boolean, val next: Boolean, val success: Boolean)
        val frames = states.map { Frame(it.pages, it.hasNextPage, it.isFetching, it.isFetchingNextPage, it.isSuccess) }
        assertEquals(
            listOf(
                Frame(listOf(1), hasNext = true, fetching = true, next = false, success = true),
                Frame(listOf(1), hasNext = true, fetching = false, next = false, success = true),
                Frame(listOf(1), hasNext = true, fetching = true, next = true, success = true),
                Frame(listOf(1, 2), hasNext = true, fetching = false, next = false, success = true),
            ),
            frames,
        )
        // The refetch started from the cached first param (1), not from initialPageParam (0).
        assertEquals(listOf(1, 2), latest.data!!.pageParams)
    }

    // TanStack: should cancel the query function when there are no more subscriptions
    @Test
    fun RQ_useInfiniteQuery_26_leavingCancelsQueryFunctionWithCancelOnUnsubscribe() {
        val client = env.client()
        var cancelled = false
        // Native default (D20) lets the running attempt finish; cancelOnUnsubscribe = true matches TanStack's abort.
        val options = numbers(
            cancelOnUnsubscribe = true,
            getNextPageParam = { _, _, _, _ -> null },
            fetch = {
                try {
                    delay(1000)
                    it
                } catch (e: CancellationException) {
                    cancelled = true
                    throw e
                }
            },
        )
        var show by mutableStateOf(true)
        rule.setContent {
            QueryClientProvider(client) {
                if (show) rememberInfiniteQuery(options)
            }
        }
        env.settle()
        assertEquals(FetchStatus.Fetching, client.queryState(key)!!.fetchStatus)

        show = false
        env.settle()
        assertTrue(cancelled)
    }

    // TanStack: should use provided custom queryClient
    @Test
    fun RQ_useInfiniteQuery_27_usesClientParameterWithoutProvider() {
        val client = env.client()
        val options = InfiniteQueryOptions<String, Int>(
            queryKey = key,
            initialPageParam = 0,
            getNextPageParam = { _, _, _, _ -> null },
        ) { delay(10); "custom client" }
        lateinit var latest: InfiniteQueryResult<String, Int>
        rule.setContent {
            val result by rememberInfiniteQuery(options, client)
            latest = result
        }
        env.advance(11)
        assertEquals(listOf("custom client"), latest.pages)
    }

    // TanStack: should not fetch when queryFn is skipToken, and fetch once it is replaced
    @Test
    fun RQ_useInfiniteQuery_28_skipTokenThenRealFunctionFetchesOnce() {
        val client = env.client()
        var calls = 0
        val realFn: suspend (PageContext<Int>) -> String = { ctx ->
            calls++
            delay(10)
            "comments for 1 page ${ctx.pageParam}"
        }
        var postId by mutableStateOf<String?>(null)
        lateinit var latest: InfiniteQueryResult<String, Int>
        rule.setContent {
            QueryClientProvider(client) {
                val queryFn: suspend (PageContext<Int>) -> String = if (postId != null) realFn else skipToken
                val result by rememberInfiniteQuery(
                    InfiniteQueryOptions(
                        queryKey = key,
                        initialPageParam = 0,
                        getNextPageParam = { _, _, _, _ -> 12 },
                        queryFn = queryFn,
                    ),
                )
                latest = result
            }
        }
        env.settle()
        assertFalse(latest.isFetching)
        env.advance(11)
        assertEquals(0, calls)
        assertFalse(latest.isFetching)
        assertNull(latest.data)

        postId = "1"
        env.advance(11)
        assertEquals(1, calls)
        assertEquals(listOf("comments for 1 page 0"), latest.pages)
    }
}

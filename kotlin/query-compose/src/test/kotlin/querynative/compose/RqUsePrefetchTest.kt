package querynative.compose

import androidx.compose.runtime.getValue
import androidx.compose.ui.test.junit4.createComposeRule
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import querynative.FetchStatus
import querynative.InfiniteQueryOptions
import querynative.InfiniteQueryResult
import querynative.QueryClient
import querynative.QueryOptions
import querynative.QueryResult
import querynative.QueryStatus
import querynative.StaleTime
import querynative.queryKeyOf
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.seconds

/** usePrefetchQuery / usePrefetchInfiniteQuery: the prefetch part, with rememberQuery in place of the suspense child. */
@RunWith(RobolectricTestRunner::class)
class RqUsePrefetchTest {
    @get:Rule
    val rule = createComposeRule()

    private val env = TestEnv(rule)

    /** Fills the cache before the first frame, as `queryClient.query(...)` does in TanStack. */
    private fun warm(client: QueryClient, block: suspend () -> Unit, ms: Long) {
        client.scope.launch { block() }
        // Virtual time only: nothing is composed yet, and the rule's waitForIdle with no content waits ~2 s each call.
        env.scheduler.advanceTimeBy(ms)
        env.scheduler.runCurrent()
    }

    // TanStack: should prefetch query if query state does not exist
    @Test
    fun RQ_usePrefetchQuery_1_prefetchOnCompositionChildJoinsIt() {
        val client = env.client()
        val key = queryKeyOf("prefetch", 1)
        var prefetchCalls = 0
        var childCalls = 0
        val prefetchOptions = QueryOptions(key) { prefetchCalls++; delay(10); "prefetchQuery" }
        val childOptions = QueryOptions(key) { childCalls++; delay(10); "useSuspenseQuery" }
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                PrefetchQuery(prefetchOptions)
                val result by rememberQuery(childOptions)
                Record(states, result)
            }
        }
        assertTrue(states.first().isLoading)
        env.advance(10)
        assertEquals("prefetchQuery", states.last().data)
        assertEquals(1, prefetchCalls)
        assertEquals(0, childCalls)
    }

    // TanStack: should not prefetch query if query state exists
    @Test
    fun RQ_usePrefetchQuery_2_existingQueryIsNotPrefetched() {
        val client = env.client()
        val key = queryKeyOf("prefetch", 2)
        var calls = 0
        // TanStack's suspense child enforces a staleTime of at least 1 s; rememberQuery gets it explicitly.
        val options = QueryOptions(key, staleTime = StaleTime.Fixed(1.seconds)) {
            calls++
            delay(10)
            "The usePrefetchQuery hook is smart!"
        }
        warm(client, { client.prefetchQuery(options) }, 10)
        calls = 0

        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                PrefetchQuery(options)
                val result by rememberQuery(options)
                Record(states, result)
            }
        }
        env.settle()
        assertEquals("The usePrefetchQuery hook is smart!", states.first().data)
        assertTrue(states.none { it.isFetching })
        assertEquals(0, calls)
    }

    // TanStack: should let errors fall through and not refetch failed queries
    @Test
    fun RQ_usePrefetchQuery_3_erroredQueryIsNotPrefetchedAgain() {
        val client = env.client()
        val key = queryKeyOf("prefetch", 3)
        var calls = 0
        val options = QueryOptions(key, retryOnMount = false) {
            calls++
            delay(10)
            if (calls == 1) throw Boom("Oops! Server error!")
            "Not an error"
        }
        warm(client, { client.prefetchQuery(options) }, 10)
        assertEquals(QueryStatus.Error, client.queryState(key)!!.status)
        calls = 0

        // The error boundary part is N/A on native; the child shows the error instead (retryOnMount = false keeps
        // the child itself from refetching, like the suspense child that throws to the boundary).
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                PrefetchQuery(options)
                val result by rememberQuery(options)
                Record(states, result)
            }
        }
        env.advance(10)
        assertTrue(states.all { it.isError && it.data == null })
        assertEquals("Oops! Server error!", states.last().error?.message)
        assertEquals(0, calls)
    }

    // TanStack: should not create a suspense waterfall if prefetch is fired
    @Test
    fun RQ_usePrefetchQuery_6_prefetchesRunInParallel() {
        val client = env.client()
        val counts = IntArray(3)
        val texts = listOf("Prefetch is nice!", "Prefetch is really nice!!", "Prefetch does not create waterfalls!!")
        val options = List(3) { i ->
            QueryOptions(queryKeyOf("waterfall", i)) { counts[i]++; delay(10); texts[i] }
        }
        val results = arrayOfNulls<QueryResult<String>>(3)
        rule.setContent {
            QueryClientProvider(client) {
                options.forEach { PrefetchQuery(it) }
                options.forEachIndexed { i, o ->
                    val result by rememberQuery(o)
                    results[i] = result
                }
            }
        }
        options.forEach { assertEquals(FetchStatus.Fetching, client.queryState(it.queryKey)!!.fetchStatus) }

        env.advance(10)
        assertEquals(texts, results.map { it!!.data })
        assertEquals(listOf(1, 1, 1), counts.toList())
    }

    private val pagesData = listOf(
        "Do you fetch on render?",
        "Or do you render as you fetch?",
        "Either way, Tanstack Query helps you!",
    )

    private fun infiniteOptions(key: Any, data: List<String>, onCall: () -> Unit, staleSeconds: Int? = null) =
        InfiniteQueryOptions<String, Int>(
            queryKey = queryKeyOf("prefetch-infinite", key),
            initialPageParam = 0,
            getNextPageParam = { _, all, _, _ -> if (all.size < data.size) all.size else null },
            staleTime = staleSeconds?.let { StaleTime.Fixed(it.seconds) },
        ) { ctx -> onCall(); delay(10); data[ctx.pageParam] }

    // TanStack: should prefetch an infinite query if query state does not exist
    @Test
    fun RQ_usePrefetchInfiniteQuery_1_prefetchLoadsAllPagesOnComposition() {
        val client = env.client()
        var calls = 0
        val options = infiniteOptions(1, pagesData, { calls++ })
        val states = mutableListOf<InfiniteQueryResult<String, Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                PrefetchInfiniteQuery(options.copy(pages = pagesData.size))
                val result by rememberInfiniteQuery(options)
                Record(states, result)
            }
        }
        assertTrue(states.first().isLoading)
        env.advance(30)

        val last = states.last()
        assertEquals(pagesData, last.pages)
        // TanStack clicks "Next Page" twice and sees no new fetch: every page is already loaded.
        assertFalse(last.hasNextPage)
        last.fetchNextPage()
        env.advance(10)
        assertEquals(pagesData, states.last().pages)
        assertEquals(3, calls)
    }

    // TanStack: should not display fallback if the query cache is already populated
    @Test
    fun RQ_usePrefetchInfiniteQuery_2_cachedPagesShowOnFirstFrame() {
        val client = env.client()
        var calls = 0
        val data = listOf("Prefetch rocks!", "No waterfalls, boy!", "Tanstack Query #ftw")
        // As in RQ_usePrefetchQuery_2, the suspense child's minimum staleTime is given explicitly.
        val options = infiniteOptions(2, data, { calls++ }, staleSeconds = 1)
        warm(client, { client.prefetchInfiniteQuery(options.copy(pages = 3)) }, 30)
        calls = 0

        val states = mutableListOf<InfiniteQueryResult<String, Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                PrefetchInfiniteQuery(options)
                val result by rememberInfiniteQuery(options)
                Record(states, result)
            }
        }
        env.settle()
        assertEquals(data, states.first().pages)
        assertTrue(states.first().isSuccess)
        assertTrue(states.none { it.isFetching })
        assertNull(states.first().error)
        assertEquals(0, calls)
    }
}

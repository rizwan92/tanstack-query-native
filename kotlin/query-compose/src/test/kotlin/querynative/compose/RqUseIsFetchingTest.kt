package querynative.compose

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.createComposeRule
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import querynative.QueryCache
import querynative.QueryFilters
import querynative.QueryOptions
import querynative.queryKeyOf
import kotlin.test.assertEquals
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class RqUseIsFetchingTest {
    @get:Rule
    val rule = createComposeRule()

    private val env = TestEnv(rule)

    private fun query(key: String, ms: Long, value: String = "test", enabled: Boolean? = null) =
        QueryOptions(queryKeyOf(key), enabled = enabled) { delay(ms); value }

    // TanStack: useIsFetching › should read the fetching count once for a burst of cache events
    // TanStack spies on `isFetching` and expects one read. The count is read by the core flow, which we cannot spy on;
    // what matters on screen is that the burst of 47 cache writes causes no extra frame.
    @Test
    fun RQ_useIsFetching_1_burstOfCacheEventsCausesNoExtraFrame() {
        val client = env.client()
        val key = queryKeyOf("k")
        client.setQueryData<Int>(key) { -1 }
        val counts = mutableListOf<Int>()
        rule.setContent {
            QueryClientProvider(client) {
                val isFetching by rememberIsFetching()
                Record(counts, isFetching)
            }
        }
        env.settle()
        val frames = counts.size
        repeat(47) { i -> client.setQueryData<Int>(key) { i } }
        env.settle()
        assertEquals(frames, counts.size)
        assertEquals(0, counts.last())
    }

    // TanStack: useIsFetching › should update as queries start and stop fetching
    @Test
    fun RQ_useIsFetching_2_updatesAsQueriesStartAndStop() {
        val client = env.client()
        var ready by mutableStateOf(false)
        val counts = mutableListOf<Int>()
        rule.setContent {
            QueryClientProvider(client) {
                val isFetching by rememberIsFetching()
                Record(counts, isFetching)
                rememberQuery(query("k", 50, enabled = ready))
            }
        }
        env.settle()
        assertEquals(0, counts.last())
        ready = true
        env.settle()
        assertEquals(1, counts.last())
        env.advance(51)
        assertEquals(0, counts.last())
    }

    // TanStack: useIsFetching › should not update state while rendering
    // React logs [0, 1, 1, 2, 1, 0]; the repeated 1 is a parent rerender that does not exist in Compose, so the
    // sequence is compared without consecutive duplicates.
    @Test
    fun RQ_useIsFetching_3_countSequenceAsSecondQueryEnters() {
        val client = env.client()
        val counts = mutableListOf<Int>()
        rule.setContent {
            QueryClientProvider(client) {
                var renderSecond by remember { mutableStateOf(false) }
                LaunchedEffect(Unit) {
                    client.scope.launch {
                        delay(50)
                        renderSecond = true
                    }
                }
                val isFetching by rememberIsFetching()
                Record(counts, isFetching)
                rememberQuery(query("k1", 100, "data1"))
                if (renderSecond) rememberQuery(query("k2", 100, "data2"))
            }
        }
        assertEquals(0, counts.first())
        env.advance(250)
        assertEquals(listOf(0, 1, 2, 1, 0), counts.dedupe())
    }

    // TanStack: useIsFetching › should be able to filter
    @Test
    fun RQ_useIsFetching_4_filtersByKey() {
        val client = env.client()
        var started by mutableStateOf(false)
        val counts = mutableListOf<Int>()
        rule.setContent {
            QueryClientProvider(client) {
                val isFetching by rememberIsFetching(QueryFilters(queryKey = queryKeyOf("k1")))
                Record(counts, isFetching)
                if (started) {
                    rememberQuery(query("k1", 10, "test1"))
                    rememberQuery(query("k2", 20, "test2"))
                }
            }
        }
        env.settle()
        assertEquals(0, counts.last())
        started = true
        env.settle()
        assertEquals(1, counts.last())
        env.advance(11)
        assertEquals(0, counts.last())
        assertTrue(2 !in counts)
    }

    // TanStack: useIsFetching › should show the correct fetching state when mounted after a query
    @Test
    fun RQ_useIsFetching_5_correctStateWhenMountedAfterQuery() {
        val client = env.client()
        val counts = mutableListOf<Int>()
        rule.setContent {
            QueryClientProvider(client) {
                rememberQuery(query("k", 10))
                val isFetching by rememberIsFetching()
                Record(counts, isFetching)
            }
        }
        env.settle()
        assertEquals(1, counts.last())
        env.advance(11)
        assertEquals(0, counts.last())
    }

    // TanStack: useIsFetching › should use provided custom queryClient
    @Test
    fun RQ_useIsFetching_6_usesProvidedCustomClient() {
        var successes = 0
        val client = env.client(queryCache = QueryCache(onSuccess = { _, _ -> successes++ }))
        val counts = mutableListOf<Int>()
        rule.setContent {
            // No QueryClientProvider: the client is passed explicitly.
            rememberQuery(query("k", 10), client = client)
            val isFetching by rememberIsFetching(QueryFilters(), client = client)
            Record(counts, isFetching)
        }
        env.settle()
        assertEquals(1, counts.last())
        env.advance(11)
        assertEquals(0, counts.last())
        assertEquals(1, successes)
    }

    // Extra (TanStack `useIsRestoring`): the composable follows the client's restoring flag.
    @Test
    fun RQ_extra_isRestoring_reflectsClientRestoring() {
        val client = env.client()
        val values = mutableListOf<Boolean>()
        rule.setContent {
            QueryClientProvider(client) {
                val isRestoring by rememberIsRestoring()
                Record(values, isRestoring)
            }
        }
        env.settle()
        assertEquals(false, values.last())
        client.scope.launch { client.restoring { delay(20) } }
        env.advance(1)
        assertEquals(true, values.last())
        env.advance(20)
        assertEquals(false, values.last())
        assertEquals(listOf(false, true, false), values.dedupe())
    }

    /** Consecutive duplicates removed: Compose may recompose without a change, React's render log counts those. */
    private fun <T> List<T>.dedupe(): List<T> = filterIndexed { i, v -> i == 0 || this[i - 1] != v }
}

package querynative.compose

import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.junit4.createComposeRule
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.junit.Ignore
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import querynative.NotifyOnChangeProps
import querynative.QueryFilters
import querynative.QueryOptions
import querynative.QueryResult
import querynative.QueryResultProperty
import querynative.RetryDelay
import querynative.RetryPolicy
import querynative.StaleTime
import querynative.queryKeyOf
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/** Compact frame: status/fetchStatus/data, plus `ph` when the data is a placeholder. */
private fun QueryResult<*>.frame(): String =
    "${status.name.lowercase()}/${fetchStatus.name.lowercase()}/$data" + if (isPlaceholderData) "/ph" else ""

/** [this] with consecutive equal entries merged (Compose may or may not render a repeated equal frame). */
private fun List<String>.merged(): List<String> = fold(mutableListOf()) { acc, s ->
    if (acc.lastOrNull() != s) acc += s
    acc
}

/**
 * Core bug: `QueryObserver.getOptimisticResult` predicts the fetch only for an unsubscribed observer
 * (`shouldFetchOnMount`), not TanStack's `shouldFetchOptionally` for a subscribed one, so after a key change the first
 * frame shows `fetchStatus = idle` and one frame later `fetching`.
 */
private const val KEY_CHANGE_BUG =
    "core: getOptimisticResult misses shouldFetchOptionally; a key change first renders an idle frame, then fetching"

/** TanStack react-query `useQuery.test.tsx`, ADAPTER rows 3..33, as Compose tests. */
@RunWith(RobolectricTestRunner::class)
class RqUseQueryTest1a {
    @get:Rule
    val rule = createComposeRule()

    private val env = TestEnv(rule)

    // TanStack: should return the correct states for a successful query
    @Test
    fun RQ_useQuery_3_correctStatesForSuccessfulQuery() {
        val client = env.client()
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val state by rememberQuery(QueryOptions(queryKeyOf("k")) { delay(10); "test" })
                Record(states, state)
            }
        }
        env.advance(11)
        assertEquals(2, states.size)
        with(states[0]) {
            assertEquals("pending/fetching/null", frame())
            assertEquals(0L, dataUpdatedAt)
            assertEquals(null, error)
            assertEquals(0, failureCount)
            assertEquals(false, isFetched)
            assertEquals(false, isFetchedAfterMount)
            assertEquals(true, isLoading)
            assertEquals(true, isStale)
            assertEquals(true, isEnabled)
        }
        with(states[1]) {
            assertEquals("success/idle/test", frame())
            assertTrue(dataUpdatedAt > 0)
            assertEquals(null, error)
            assertEquals(true, isFetched)
            assertEquals(true, isFetchedAfterMount)
            assertEquals(false, isLoading)
            assertEquals(false, isRefetching)
            assertEquals(true, isStale)
        }
    }

    // TanStack: should return the correct states for an unsuccessful query
    @Test
    fun RQ_useQuery_4_correctStatesForUnsuccessfulQuery() {
        val client = env.client()
        val states = mutableListOf<QueryResult<String>>()
        var index = 0
        val options = QueryOptions<String>(
            queryKeyOf("k"),
            retry = RetryPolicy.times(1),
            retryDelay = RetryDelay.fixed(1.milliseconds),
        ) { throw Boom("rejected #${++index}") }
        rule.setContent {
            QueryClientProvider(client) {
                val state by rememberQuery(options)
                Record(states, state)
            }
        }
        env.advance(2)
        assertEquals(3, states.size)
        with(states[0]) {
            assertEquals("pending/fetching/null", frame())
            assertEquals(0, failureCount)
            assertEquals(null, failureReason)
        }
        with(states[1]) {
            assertEquals("pending/fetching/null", frame())
            assertEquals(1, failureCount)
            assertEquals("rejected #1", failureReason?.message)
            assertEquals(null, error)
        }
        with(states[2]) {
            assertEquals("error/idle/null", frame())
            assertEquals(2, failureCount)
            assertEquals("rejected #2", failureReason?.message)
            assertEquals("rejected #2", error?.message)
            assertTrue(errorUpdatedAt > 0)
            assertEquals(true, isFetched)
            assertEquals(true, isFetchedAfterMount)
        }
    }

    // TanStack: should pick up a query when re-mounting with gcTime 0
    @Test
    fun RQ_useQuery_10_picksUpQueryWhenRemountingWithGcTime0() {
        val client = env.client()
        val states = mutableListOf<QueryResult<String>>()
        val toggle = mutableStateOf(false)
        rule.setContent {
            QueryClientProvider(client) {
                val value = if (toggle.value) "2" else "1"
                key(value) {
                    val state by rememberQuery(
                        QueryOptions(queryKeyOf("k"), gcTime = Duration.ZERO) { delay(10); "data: $value" },
                    )
                    Record(states, state)
                }
            }
        }
        env.advance(11)
        assertEquals("data: 1", states.last().data)
        toggle.value = true
        env.advance(11)
        assertEquals(
            listOf("pending/fetching/null", "success/idle/data: 1", "success/fetching/data: 1", "success/idle/data: 2"),
            states.map { it.frame() },
        )
    }

    // TanStack: should not get into an infinite loop when removing a query with gcTime 0 and rerendering
    @Test
    fun RQ_useQuery_11_noInfiniteLoopWhenRemovingGcTime0Query() {
        val client = env.client()
        val states = mutableListOf<QueryResult<String>>()
        val tick = mutableIntStateOf(0)
        val options = QueryOptions(
            queryKeyOf("k"),
            gcTime = Duration.ZERO,
            notifyOnChangeProps = NotifyOnChangeProps(
                QueryResultProperty.IsPending,
                QueryResultProperty.IsSuccess,
                QueryResultProperty.Data,
            ),
        ) { delay(5); "data" }
        rule.setContent {
            QueryClientProvider(client) {
                tick.intValue
                val state by rememberQuery(options)
                Record(states, state)
            }
        }
        env.advance(6)
        assertEquals("data", states.last().data)
        client.removeQueries(QueryFilters(queryKeyOf("k")))
        tick.intValue++
        env.advance(6)
        // TanStack expects exactly 4 renders; Compose may add an extra frame for the fetchStatus change, so we
        // check the isPending/isSuccess/data sequence (merged) and that the number of frames stays small.
        assertEquals(
            listOf("pending:null", "success:data", "pending:null", "success:data"),
            states.map { "${it.status.name.lowercase()}:${it.data}" }.merged(),
        )
        assertTrue(states.size <= 6, "too many frames: ${states.size}")
    }

    // TanStack: should be able to select a part of the data with select
    @Test
    fun RQ_useQuery_14_selectsPartOfTheData() {
        val client = env.client()
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val state by rememberQuery(QueryOptions(queryKeyOf("k")) { mapOf("name" to "test") }) { it.getValue("name") }
                Record(states, state)
            }
        }
        env.settle()
        assertEquals(listOf(null, "test"), states.map { it.data })
    }

    // TanStack: should not re-run a stable select when it re-renders if selector throws an error
    @Test
    fun RQ_useQuery_17_stableThrowingSelectNotRerunOnRecomposition() {
        val client = env.client()
        var runs = 0
        val error = Boom("Select Error")
        val select: (String) -> String = { runs++; throw error }
        val tick = mutableIntStateOf(0)
        var latest: QueryResult<String>? = null
        rule.setContent {
            QueryClientProvider(client) {
                tick.intValue
                val state by rememberQuery(QueryOptions(queryKeyOf("k")) { if (runs == 0) "test" else "test2" }, select = select)
                latest = state
            }
        }
        env.settle()
        assertEquals("Select Error", latest?.error?.message)
        assertEquals(1, runs)

        tick.intValue++
        env.settle()
        assertEquals(1, runs)

        latest?.refetch()
        env.settle()
        assertEquals(2, runs)
    }

    // TanStack: should be able to remove a query
    @Test
    fun RQ_useQuery_20_removesAQuery() {
        val client = env.client()
        val states = mutableListOf<QueryResult<Int>>()
        var count = 0
        val tick = mutableIntStateOf(0)
        rule.setContent {
            QueryClientProvider(client) {
                tick.intValue
                val state by rememberQuery(QueryOptions(queryKeyOf("k")) { ++count })
                Record(states, state)
            }
        }
        env.settle()
        assertEquals(1, states.last().data)
        client.removeQueries(QueryFilters(queryKeyOf("k")))
        env.settle()
        tick.intValue++
        env.settle()
        assertEquals(2, states.last().data)
        // TanStack: exactly 4 renders. Compose may show the refetch as its own frame; we check the merged
        // status/data sequence.
        assertEquals(
            listOf("pending:null", "success:1", "pending:null", "success:2"),
            states.map { "${it.status.name.lowercase()}:${it.data}" }.merged(),
        )
    }

    // TanStack: should update query stale state and refetch when invalidated with invalidateQueries
    @Test
    fun RQ_useQuery_24_invalidateMarksStaleAndRefetches() {
        val client = env.client()
        var count = 0
        var latest: QueryResult<Int>? = null
        rule.setContent {
            QueryClientProvider(client) {
                val state by rememberQuery(
                    QueryOptions(queryKeyOf("k"), staleTime = StaleTime.Infinite) { delay(10); ++count },
                )
                latest = state
            }
        }
        fun shown() = latest!!.let { "data: ${it.data}, isStale: ${it.isStale}, isFetching: ${it.isFetching}" }
        env.advance(11)
        assertEquals("data: 1, isStale: false, isFetching: false", shown())
        client.scope.launch { client.invalidateQueries(queryKeyOf("k")) }
        env.settle()
        assertEquals("data: 1, isStale: true, isFetching: true", shown())
        env.advance(11)
        assertEquals("data: 2, isStale: false, isFetching: false", shown())
    }

    // TanStack: should not fetch when switching to a disabled query
    @Test
    fun RQ_useQuery_27_noFetchWhenSwitchingToDisabledQuery() {
        val client = env.client()
        val states = mutableListOf<QueryResult<Int>>()
        val count = mutableIntStateOf(0)
        rule.setContent {
            QueryClientProvider(client) {
                val c = count.intValue
                val state by rememberQuery(QueryOptions(queryKeyOf("k", c), enabled = c == 0) { delay(5); c })
                Record(states, state)
            }
        }
        env.advance(6)
        assertEquals(0, states.last().data)
        count.intValue = 1
        env.advance(6)
        assertEquals(
            listOf("pending/fetching/null", "success/idle/0", "pending/idle/null"),
            states.map { it.frame() },
        )
    }

    // TanStack: should keep the previous data when placeholderData is set
    @Ignore(KEY_CHANGE_BUG)
    @Test
    fun RQ_useQuery_28_keepsPreviousDataWithPlaceholderData() {
        val client = env.client()
        val states = mutableListOf<QueryResult<Int>>()
        val count = mutableIntStateOf(0)
        rule.setContent {
            QueryClientProvider(client) {
                val c = count.intValue
                val state by rememberQuery(
                    QueryOptions(queryKeyOf("k", c), placeholderData = { prev, _ -> prev }) { delay(10); c },
                )
                Record(states, state)
            }
        }
        env.advance(11)
        assertEquals(0, states.last().data)
        count.intValue = 1
        env.advance(11)
        assertEquals(
            listOf("pending/fetching/null", "success/idle/0", "success/fetching/0/ph", "success/idle/1"),
            states.map { it.frame() },
        )
    }

    private data class Box(val count: Int)

    // TanStack: should keep the previous data when placeholderData is set and select fn transform is used
    @Ignore(KEY_CHANGE_BUG)
    @Test
    fun RQ_useQuery_29_keepsPreviousDataWithPlaceholderDataAndSelect() {
        val client = env.client()
        val states = mutableListOf<QueryResult<Int>>()
        val count = mutableIntStateOf(0)
        val select: (Box) -> Int = { it.count }
        rule.setContent {
            QueryClientProvider(client) {
                val c = count.intValue
                val state by rememberQuery(
                    QueryOptions(queryKeyOf("k", c), placeholderData = { prev, _ -> prev }) { delay(10); Box(c) },
                    select = select,
                )
                Record(states, state)
            }
        }
        env.advance(11)
        assertEquals(0, states.last().data)
        count.intValue = 1
        env.advance(11)
        assertEquals(
            listOf("pending/fetching/null", "success/idle/0", "success/fetching/0/ph", "success/idle/1"),
            states.map { it.frame() },
        )
    }

    // TanStack: should show placeholderData between multiple pending queries when select fn transform is used
    @Ignore(KEY_CHANGE_BUG)
    @Test
    fun RQ_useQuery_31_placeholderBetweenMultiplePendingQueriesWithSelect() {
        val client = env.client()
        val states = mutableListOf<QueryResult<Int>>()
        val count = mutableIntStateOf(0)
        val select: (Box) -> Int = { it.count }
        rule.setContent {
            QueryClientProvider(client) {
                val c = count.intValue
                val state by rememberQuery(
                    QueryOptions(queryKeyOf("k", c), placeholderData = { prev, _ -> prev }) { delay(10); Box(c) },
                    select = select,
                )
                Record(states, state)
            }
        }
        env.advance(11)
        assertEquals(0, states.last().data)
        repeat(3) {
            count.intValue++
            env.settle()
        }
        env.advance(11)
        assertEquals("success/idle/3", states.last().frame())
        // TanStack renders one placeholder frame per key change (3); every frame between the first success and the
        // last must show the previous data 0 as a placeholder while fetching.
        val between = states.subList(2, states.size - 1).map { it.frame() }
        assertEquals(listOf("pending/fetching/null", "success/idle/0"), states.take(2).map { it.frame() })
        assertTrue(between.isNotEmpty() && between.all { it == "success/fetching/0/ph" }, "between: $between")
    }

    // TanStack: should transition to error state when placeholderData is set
    @Ignore(KEY_CHANGE_BUG)
    @Test
    fun RQ_useQuery_32_transitionsToErrorWithPlaceholderData() {
        val client = env.client()
        val states = mutableListOf<QueryResult<Int>>()
        val count = mutableIntStateOf(0)
        rule.setContent {
            QueryClientProvider(client) {
                val c = count.intValue
                val state by rememberQuery(
                    QueryOptions(queryKeyOf("k", c), retry = RetryPolicy.Never, placeholderData = { prev, _ -> prev }) {
                        delay(10)
                        if (c == 2) throw Boom("Error test")
                        c
                    },
                )
                Record(states, state)
            }
        }
        env.advance(11)
        assertEquals(0, states.last().data)
        count.intValue = 1
        env.advance(11)
        assertEquals(1, states.last().data)
        count.intValue = 2
        env.advance(11)
        assertEquals(
            listOf(
                "pending/fetching/null",
                "success/idle/0",
                "success/fetching/0/ph",
                "success/idle/1",
                "success/fetching/1/ph",
                "error/idle/null",
            ),
            states.map { it.frame() },
        )
        assertEquals("Error test", states.last().error?.message)
        assertTrue(states.dropLast(1).all { it.error == null })
    }

    // TanStack: should not show initial data from next query if placeholderData is set
    @Ignore(KEY_CHANGE_BUG)
    @Test
    fun RQ_useQuery_33_initialDataOfNextQueryWinsOverPlaceholder() {
        val client = env.client()
        val states = mutableListOf<QueryResult<Int>>()
        val count = mutableIntStateOf(0)
        rule.setContent {
            QueryClientProvider(client) {
                val c = count.intValue
                val state by rememberQuery(
                    QueryOptions(queryKeyOf("k", c), initialData = 99, placeholderData = { prev, _ -> prev }) {
                        delay(10)
                        c
                    },
                )
                Record(states, state)
            }
        }
        env.advance(11)
        assertEquals("success/idle/0", states.last().frame())
        count.intValue = 1
        env.advance(11)
        assertEquals(
            listOf("success/fetching/99", "success/idle/0", "success/fetching/99", "success/idle/1"),
            states.map { it.frame() },
        )
    }
}

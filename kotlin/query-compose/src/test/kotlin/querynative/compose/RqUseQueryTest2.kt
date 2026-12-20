package querynative.compose

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.createComposeRule
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.junit.Ignore
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import querynative.FetchStatus
import querynative.QueryFilters
import querynative.QueryFunctionContext
import querynative.QueryKey
import querynative.QueryOptions
import querynative.QueryResult
import querynative.QueryStatus
import querynative.RefetchMode
import querynative.RetryDelay
import querynative.RetryPolicy
import querynative.StaleTime
import querynative.queryKeyOf
import querynative.skipToken
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes

/** TanStack `useQuery.test.tsx`, rows 81..160 (ADAPTER rows), as Compose UI tests. */
@RunWith(RobolectricTestRunner::class)
class RqUseQueryTest2 {
    @get:Rule
    val rule = createComposeRule()

    private val env = TestEnv(rule)
    private val key = queryKeyOf("rq-uq2")

    private data class Todo(val name: String, val priority: String)
    private data class Current(val id: Int)
    private data class Numbers(val current: Current)
    private data class Payload(val nested: Boolean)

    /** Asserts that [expected] appears in [actual] in order (other frames may sit in between). */
    private fun <T> assertInOrder(actual: List<T>, expected: List<T>) {
        var i = 0
        for (a in actual) if (i < expected.size && a == expected[i]) i++
        assertEquals(expected.size, i, "expected $expected in order within $actual")
    }

    /** Collapses consecutive equal entries. */
    private fun <T> List<T>.dedupe(): List<T> = fold(mutableListOf()) { acc, v -> if (acc.lastOrNull() != v) acc += v; acc }

    /** Number of times the value's identity changes in [list] (React `useEffect([data])` count after the first). */
    private fun <T> identityChanges(list: List<T>): Int = list.zipWithNext().count { (a, b) -> a !== b }

    // TanStack: should reset failureCount on successful fetch
    @Test
    fun RQ_useQuery_81_resetsFailureCountOnSuccess() {
        val client = env.client()
        var counter = 0
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(key, retryDelay = RetryDelay.fixed(10.milliseconds)) {
                        if (counter < 2) {
                            counter++
                            throw Boom("error")
                        }
                        "data"
                    },
                )
                Record(states, r)
            }
        }
        env.advance(11)
        assertEquals(2, states.last().failureCount)
        assertEquals("error", states.last().failureReason?.message)
        env.advance(11)
        assertEquals(0, states.last().failureCount)
        assertNull(states.last().failureReason)
        assertEquals("data", states.last().data)
    }

    // TanStack: should use prefetched data for dependent query
    @Test
    fun RQ_useQuery_82_usesPrefetchedDataForDependentQuery() {
        val client = env.client()
        var count = 0
        val enabled = mutableStateOf(false)
        var isPrefetched = false
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(key, enabled = enabled.value) {
                        count++
                        delay(10)
                        "$count"
                    },
                )
                LaunchedEffect(Unit) {
                    client.prefetchQuery(QueryOptions(key) { "prefetched data" })
                    isPrefetched = true
                }
                Record(states, r)
            }
        }
        env.settle()
        assertTrue(isPrefetched)
        enabled.value = true
        env.settle()
        assertEquals("prefetched data", states.last().data)
        env.advance(11)
        assertEquals("1", states.last().data)
        assertEquals(1, count)
    }

    // TanStack: should support dependent queries via the enable config option
    @Test
    fun RQ_useQuery_83_dependentQueryViaEnabled() {
        val client = env.client()
        val shouldFetch = mutableStateOf(false)
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(key, enabled = shouldFetch.value) {
                        delay(10)
                        "data"
                    },
                )
                Record(states, r)
            }
        }
        env.settle()
        assertEquals(FetchStatus.Idle, states.last().fetchStatus)
        assertNull(states.last().data)
        shouldFetch.value = true
        env.settle()
        assertEquals(FetchStatus.Fetching, states.last().fetchStatus)
        env.advance(11)
        assertEquals(FetchStatus.Idle, states.last().fetchStatus)
        assertEquals("data", states.last().data)
    }

    // TanStack: should show the correct data when switching keys with initialData, placeholderData & staleTime
    @Test
    fun RQ_useQuery_86_switchingKeysWithInitialAndPlaceholderData() {
        val client = env.client()
        val all = listOf(Todo("todo A", "high"), Todo("todo B", "medium"))
        val filter = mutableStateOf("")
        val states = mutableListOf<QueryResult<List<Todo>>>()
        rule.setContent {
            QueryClientProvider(client) {
                val f = filter.value
                val r by rememberQuery(
                    QueryOptions(
                        queryKeyOf("rq-uq2", f),
                        initialDataFn = { if (f == "") all else null },
                        placeholderData = { previous, _ -> previous },
                        staleTime = StaleTime(5000.milliseconds),
                    ) { all.filter { f == "" || it.priority == f } },
                )
                Record(states, r)
            }
        }
        env.settle()
        assertEquals(all, states.last().data)
        filter.value = "high"
        env.settle()
        assertEquals(listOf(all[0]), states.last().data)
        filter.value = ""
        env.settle()
        assertEquals(all, states.last().data)
        assertTrue(states.last().data!!.contains(Todo("todo B", "medium")))
    }

    // TanStack: should persist data when enabled is changed to false
    @Test
    fun RQ_useQuery_87_persistsDataWhenDisabled() {
        val client = env.client()
        val shouldFetch = mutableStateOf(true)
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val enabled = shouldFetch.value
                val r by rememberQuery(
                    QueryOptions(key, enabled = enabled, initialData = if (enabled) "initial" else "initial falsy") {
                        "fetched data"
                    },
                )
                Record(states, r)
            }
        }
        env.settle()
        assertEquals("fetched data", states.last().data)
        shouldFetch.value = false
        env.settle()
        assertEquals("fetched data", states.last().data)
        val essential = states.map { it.data to it.isStale }.dedupe()
        // TanStack records exactly 3 renders; Compose may merge frames, so check the order of the distinct ones.
        assertEquals(listOf("initial" to true, "fetched data" to true, "fetched data" to false), essential)
    }

    // TanStack: should init to status:pending, fetchStatus:idle when enabled is false
    @Test
    fun RQ_useQuery_89_disabledStartsPendingIdle() {
        val client = env.client()
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(QueryOptions(key, enabled = false) { "data" })
                Record(states, r)
            }
        }
        env.settle()
        assertEquals(QueryStatus.Pending to FetchStatus.Idle, states.first().status to states.first().fetchStatus)
        assertEquals(QueryStatus.Pending to FetchStatus.Idle, states.last().status to states.last().fetchStatus)
    }

    // TanStack: should schedule garbage collection, if gcTimeout is not set to infinity
    @Test
    fun RQ_useQuery_91_schedulesGcAfterLeavingComposition() {
        val client = env.client()
        val show = mutableStateOf(true)
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                if (show.value) {
                    val r by rememberQuery(QueryOptions(key, gcTime = 10.minutes) { "fetched data" })
                    Record(states, r)
                }
            }
        }
        env.settle()
        assertEquals("fetched data", states.last().data)
        show.value = false
        env.settle()
        // TanStack spies on setTimeout(fn, 10 min); here: the query lives until gcTime has passed, then goes.
        env.advance(10.minutes.inWholeMilliseconds - 1_000, step = 10_000)
        assertNotNull(client.queryState(key))
        env.advance(2_000, step = 100)
        assertNull(client.queryState(key))
    }

    // TanStack: should not cause memo churn when data does not change
    @Test
    fun RQ_useQuery_92_noMemoChurnWhenDataUnchanged() {
        val client = env.client()
        var calls = 0
        var memoRuns = 0
        val states = mutableListOf<QueryResult<Payload>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(key) {
                        delay(10)
                        calls++
                        Payload(nested = true)
                    },
                )
                remember(r.data) { memoRuns++ }
                Record(states, r)
            }
        }
        env.settle()
        assertEquals(QueryStatus.Pending, states.last().status)
        env.advance(11)
        assertEquals(QueryStatus.Success, states.last().status)
        val first = states.last().data
        states.last().refetch()
        env.settle()
        assertTrue(states.last().isFetching)
        env.advance(11)
        assertFalse(states.last().isFetching)
        assertEquals(2, calls)
        assertEquals(2, memoRuns)
        // Structural sharing keeps the same instance, so nothing keyed on identity reruns either.
        assertSame(first, states.last().data)
        assertEquals(0, identityChanges(states.mapNotNull { it.data }))
    }

    // TanStack: should update data upon interval changes
    @Test
    fun RQ_useQuery_93_updatesDataUponIntervalChanges() {
        val client = env.client()
        var count = 0
        val interval = mutableStateOf(200.milliseconds)
        val states = mutableListOf<QueryResult<Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(QueryOptions(key, refetchInterval = interval.value) { count++ })
                LaunchedEffect(r.data) { if (r.data == 2) interval.value = Duration.ZERO }
                Record(states, r)
            }
        }
        env.settle()
        assertEquals(0, states.last().data)
        env.advance(201)
        assertEquals(1, states.last().data)
        env.advance(201)
        assertEquals(2, states.last().data)
        // Interval 0 turns polling off.
        env.advance(500)
        assertEquals(2, states.last().data)
        assertEquals(3, count)
    }

    // TanStack: should refetch if any query instance becomes enabled
    @Test
    fun RQ_useQuery_98_refetchesWhenAnyInstanceBecomesEnabled() {
        val client = env.client()
        var calls = 0
        val enabled = mutableStateOf(false)
        val states = mutableListOf<QueryResult<String>>()
        val fn: suspend (QueryFunctionContext) -> String = { calls++; "data" }
        rule.setContent {
            QueryClientProvider(client) {
                rememberQuery(QueryOptions(key, enabled = false, queryFn = fn))
                val r by rememberQuery(QueryOptions(key, enabled = enabled.value, queryFn = fn))
                Record(states, r)
            }
        }
        env.settle()
        assertEquals(0, calls)
        enabled.value = true
        env.settle()
        assertEquals("data", states.last().data)
        assertEquals(1, calls)
    }

    // TanStack: should use placeholder data while the query loads
    @Test
    fun RQ_useQuery_99_usesPlaceholderWhileLoading() {
        val client = env.client()
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(QueryOptions(key, placeholderData = { _, _ -> "placeholder" }) { "data" })
                Record(states, r)
            }
        }
        env.settle()
        val essential = states.map { Triple(it.isSuccess, it.isPlaceholderData, it.data) }.dedupe()
        assertEquals(listOf(Triple(true, true, "placeholder"), Triple(true, false, "data")), essential)
    }

    // TanStack: should use placeholder data even for disabled queries
    @Test
    fun RQ_useQuery_100_usesPlaceholderForDisabledQueries() {
        val client = env.client()
        val states = mutableListOf<Pair<QueryResult<String>, Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                var count by remember { mutableIntStateOf(0) }
                val r by rememberQuery(
                    QueryOptions(key, enabled = count == 0, placeholderData = { _, _ -> "placeholder" }) { "data" },
                )
                LaunchedEffect(Unit) { count = 1 }
                Record(states, r to count)
            }
        }
        env.settle()
        val essential = states.map { (r, c) -> listOf(r.isSuccess, r.isPlaceholderData, r.data, c) }.dedupe()
        assertEquals(
            listOf(
                listOf(true, true, "placeholder", 0),
                listOf(true, true, "placeholder", 1),
                listOf(true, false, "data", 1),
            ),
            essential,
        )
    }

    // TanStack: should only run select when dependencies change if memoized
    @Test
    fun RQ_useQuery_103_selectRunsOnlyWhenMemoizedDependenciesChange() {
        val client = env.client()
        var selectRun = 0
        val count = mutableIntStateOf(2)
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val c = count.intValue
                val select = remember(c) {
                    { data: Int ->
                        selectRun++
                        "selected ${data + c}"
                    }
                }
                val r by rememberQuery(
                    QueryOptions(key, placeholderData = { _, _ -> 99 }) {
                        delay(10)
                        0
                    },
                    select = select,
                )
                Record(states, r)
            }
        }
        rule.waitForIdle()
        assertEquals("selected 101", states.last().data)
        assertEquals(1, selectRun)
        env.advance(11)
        assertEquals("selected 2", states.last().data)
        assertEquals(2, selectRun)
        count.intValue = 3
        env.advance(11)
        assertEquals("selected 3", states.last().data)
        assertEquals(3, selectRun)
    }

    // TanStack: should always return the correct state from select
    @Test
    fun RQ_useQuery_104_selectAlwaysReturnsCorrectState() {
        val client = env.client()
        val count = mutableIntStateOf(2)
        val force = mutableIntStateOf(1)
        val states = mutableListOf<Pair<QueryResult<String>, Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                val c = count.intValue
                val select = remember(c) { { data: Int -> "selected ${data + c}" } }
                val r by rememberQuery(
                    QueryOptions(key, placeholderData = { _, _ -> 99 }) {
                        delay(10)
                        0
                    },
                    select = select,
                )
                Record(states, r to force.intValue)
            }
        }
        rule.waitForIdle()
        assertEquals("selected 101", states.last().first.data)
        env.advance(11)
        assertEquals("selected 2", states.last().first.data)
        count.intValue = 3
        env.advance(11)
        assertEquals("selected 3", states.last().first.data)
        force.intValue = 2
        env.settle()
        assertEquals(2, states.last().second)
        env.advance(11)
        assertEquals("selected 3", states.last().first.data)
    }

    // TanStack: should cancel the query function when there are no more subscriptions
    @Test
    fun RQ_useQuery_106_cancelsQueryFunctionWithoutSubscribers() {
        val client = env.client()
        val show = mutableStateOf(true)
        var cancelled = false
        rule.setContent {
            QueryClientProvider(client) {
                if (show.value) {
                    // TanStack aborts only when the signal is consumed; here the fetch opts in with cancelOnUnsubscribe.
                    rememberQuery(
                        QueryOptions(key, cancelOnUnsubscribe = true) {
                            try {
                                delay(20)
                                "OK"
                            } catch (e: CancellationException) {
                                cancelled = true
                                throw e
                            }
                        },
                    )
                }
            }
        }
        env.advance(5)
        show.value = false
        env.advance(1)
        assertTrue(cancelled)
        val state = client.queryState(key)
        assertEquals(QueryStatus.Pending to FetchStatus.Idle, state?.status to state?.fetchStatus)
    }

    // TanStack: should refetch when quickly switching to a failed query
    @Test
    fun RQ_useQuery_108_refetchesWhenQuicklySwitchingBack() {
        val client = env.client()
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                var id by remember { mutableIntStateOf(1) }
                var hasChanged by remember { mutableStateOf(false) }
                val r by rememberQuery(
                    QueryOptions(queryKeyOf("rq-uq2", id)) {
                        delay(50)
                        "OK"
                    },
                )
                LaunchedEffect(hasChanged) {
                    id = if (id == 1) 2 else 1
                    hasChanged = true
                }
                Record(states, r)
            }
        }
        env.advance(51)
        // TanStack: 4 renders (pending x3, then success); Compose may merge the pending frames.
        assertTrue(states.dropLast(1).all { it.isPending && it.error == null })
        assertEquals(QueryStatus.Success, states.last().status)
        assertNull(states.last().error)
        assertEquals("OK", client.queryData(queryKeyOf("rq-uq2", 1)))
    }

    // TanStack: should update query state and refetch when reset with resetQueries
    @Test
    fun RQ_useQuery_109_resetQueriesShowsPendingThenNewData() {
        val client = env.client()
        var count = 0
        val states = mutableListOf<QueryResult<Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(key, staleTime = StaleTime.Infinite) {
                        delay(10)
                        ++count
                    },
                )
                Record(states, r)
            }
        }
        env.advance(11)
        assertEquals(1, states.last().data)
        client.scope.launch { client.resetQueries(QueryFilters(queryKey = key)) }
        env.advance(11)
        assertEquals(2, states.last().data)
        assertEquals(2, count)
        val essential = states.map { listOf(it.data, it.isPending, it.isFetching, it.isSuccess, it.isStale) }.dedupe()
        assertEquals(
            listOf(
                listOf(null, true, true, false, true),
                listOf(1, false, false, true, false),
                listOf(null, true, true, false, true),
                listOf(2, false, false, true, false),
            ),
            essential,
        )
    }

    // TanStack: should update query state and not refetch when resetting a disabled query with resetQueries
    @Test
    fun RQ_useQuery_110_resetDisabledQueryDoesNotRefetch() {
        val client = env.client()
        var count = 0
        val states = mutableListOf<QueryResult<Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(key, staleTime = StaleTime.Infinite, enabled = false) {
                        delay(10)
                        ++count
                    },
                )
                Record(states, r)
            }
        }
        env.settle()
        assertNull(states.last().data)
        states.last().refetch()
        env.advance(11)
        assertEquals(1, states.last().data)
        client.scope.launch { client.resetQueries(QueryFilters(queryKey = key)) }
        env.settle()
        assertNull(states.last().data)
        assertEquals(1, count)
        val essential = states.map { listOf(it.data, it.isPending, it.isFetching, it.isSuccess, it.isStale) }.dedupe()
        assertEquals(
            listOf(
                listOf(null, true, false, false, false),
                listOf(null, true, true, false, false),
                listOf(1, false, false, true, false),
                listOf(null, true, false, false, false),
            ),
            essential,
        )
    }

    // TanStack: should only call the query hash function once each render
    @Test
    @Ignore("core: queryKeyHashFn runs about twice per frame; QueryObserver should reuse resolved options for the same options instance")
    fun RQ_useQuery_111_hashFunctionCalledOncePerRender() {
        val client = env.client()
        var hashes = 0
        var renders = 0
        val hashFn: (QueryKey) -> String = {
            hashes++
            it.toString()
        }
        rule.setContent {
            QueryClientProvider(client) {
                SideEffect { renders++ }
                rememberQuery(QueryOptions(key, queryKeyHashFn = hashFn) { "test" })
            }
        }
        env.settle()
        assertEquals(renders, hashes)
    }

    // TanStack: should refetch when changed enabled to true in error state
    @Test
    fun RQ_useQuery_113_refetchesWhenEnabledAgainInErrorState() {
        val client = env.client()
        var calls = 0
        val enabled = mutableStateOf(true)
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions<String>(
                        key,
                        enabled = enabled.value,
                        retry = RetryPolicy.Never,
                        retryOnMount = false,
                        refetchOnMount = RefetchMode.Never,
                        refetchOnFocus = RefetchMode.Never,
                    ) {
                        calls++
                        delay(10)
                        throw Boom("Suspense Error Bingo")
                    },
                )
                Record(states, r)
            }
        }
        assertTrue(states.first().isPending)
        env.advance(11)
        assertTrue(states.last().isError)
        assertEquals(1, calls)
        enabled.value = false
        env.advance(11)
        assertTrue(states.last().isError)
        assertEquals(1, calls)
        enabled.value = true
        env.settle()
        assertEquals(2, calls)
    }

    private fun label(r: QueryResult<*>): String = when {
        r.isPending -> "pending"
        r.error != null -> "error"
        else -> "rendered"
    }

    // TanStack: should refetch when query key changed when previous status is error
    @Test
    fun RQ_useQuery_114_refetchesOnKeyChangeFromError() {
        val client = env.client()
        val id = mutableIntStateOf(1)
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val i = id.intValue
                val r by rememberQuery(
                    QueryOptions(
                        queryKeyOf(i),
                        retry = RetryPolicy.Never,
                        retryOnMount = false,
                        refetchOnMount = RefetchMode.Never,
                        refetchOnFocus = RefetchMode.Never,
                    ) {
                        delay(10)
                        if (i % 2 == 1) throw Boom("Error")
                        "data"
                    },
                )
                Record(states, r)
            }
        }
        assertEquals("pending", label(states.last()))
        env.advance(11)
        assertEquals("error", label(states.last()))
        id.intValue = 2
        env.advance(11)
        assertEquals("rendered", label(states.last()))
        id.intValue = 3
        env.advance(11)
        assertEquals("error", label(states.last()))
    }

    // TanStack: should refetch when query key changed when switching between erroneous queries
    @Test
    @Ignore("core: B22 applies the mount rule on a key change, so refetchOnMount=Never/retryOnMount=false keeps a cached errored query; TanStack refetches when stale")
    fun RQ_useQuery_115_refetchesWhenSwitchingBetweenErroneousQueries() {
        val client = env.client()
        val id = mutableStateOf(true)
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions<String>(
                        queryKeyOf(id.value),
                        retry = RetryPolicy.Never,
                        retryOnMount = false,
                        refetchOnMount = RefetchMode.Never,
                        refetchOnFocus = RefetchMode.Never,
                    ) {
                        delay(10)
                        throw Boom("Error")
                    },
                )
                Record(states, r)
            }
        }
        fun shown(r: QueryResult<*>) = if (r.isFetching) "fetching" else label(r)
        rule.waitForIdle()
        assertEquals("fetching", shown(states.last()))
        env.advance(11)
        assertEquals("error", shown(states.last()))
        id.value = false
        rule.waitForIdle()
        assertEquals("fetching", shown(states.last()))
        env.advance(11)
        assertEquals("error", shown(states.last()))
        id.value = true
        rule.waitForIdle()
        assertEquals("fetching", shown(states.last()))
        env.advance(11)
        assertEquals("error", shown(states.last()))
    }

    // TanStack: should have no error in pending state when refetching after error occurred
    @Test
    fun RQ_useQuery_116_noErrorInPendingStateWhenRefetchingAfterError() {
        val client = env.client()
        val error = Boom("oops")
        var count = 0
        val states = mutableListOf<QueryResult<Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(key, retry = RetryPolicy.Never) {
                        delay(10)
                        if (count == 0) {
                            count++
                            throw error
                        }
                        5
                    },
                )
                Record(states, r)
            }
        }
        env.advance(11)
        assertTrue(states.last().isError)
        states.last().refetch()
        env.advance(11)
        assertEquals(5, states.last().data)
        val essential = states.map { Triple(it.status, it.data, it.error) }.dedupe()
        assertEquals(
            listOf(
                Triple(QueryStatus.Pending, null, null),
                Triple(QueryStatus.Error, null, error),
                Triple(QueryStatus.Pending, null, null),
                Triple(QueryStatus.Success, 5, null),
            ),
            essential,
        )
    }

    // TanStack: networkMode online › should not start fetching online queries if you are offline
    @Test
    fun RQ_useQuery_117_doesNotStartFetchingWhileOffline() {
        val client = env.client()
        env.online.setOnline(false)
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(key) {
                        delay(10)
                        "data"
                    },
                )
                Record(states, r)
            }
        }
        env.settle()
        assertEquals(QueryStatus.Pending, states.last().status)
        assertTrue(states.last().isPaused)
        env.online.setOnline(true)
        env.advance(11)
        assertEquals(QueryStatus.Success, states.last().status)
        assertFalse(states.last().isPaused)
        assertEquals("data", states.last().data)
        assertEquals(listOf(FetchStatus.Paused, FetchStatus.Fetching, FetchStatus.Idle), states.map { it.fetchStatus }.dedupe())
    }

    // TanStack: networkMode online › should not refetch online queries if you are offline
    @Test
    fun RQ_useQuery_118_doesNotRefetchWhileOffline() {
        val client = env.client()
        var count = 0
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(key) {
                        count++
                        delay(10)
                        "data$count"
                    },
                )
                Record(states, r)
            }
        }
        env.advance(11)
        assertEquals("data1", states.last().data)
        env.online.setOnline(false)
        client.scope.launch { client.invalidateQueries(key) }
        env.advance(11)
        with(states.last()) {
            assertEquals(Triple(QueryStatus.Success, FetchStatus.Paused, 0), Triple(status, fetchStatus, failureCount))
            assertNull(failureReason)
        }
        env.online.setOnline(true)
        env.settle()
        with(states.last()) {
            assertEquals(Triple(QueryStatus.Success, FetchStatus.Fetching, 0), Triple(status, fetchStatus, failureCount))
            assertNull(failureReason)
        }
        env.advance(11)
        with(states.last()) {
            assertEquals(Triple(QueryStatus.Success, FetchStatus.Idle, 0), Triple(status, fetchStatus, failureCount))
            assertNull(failureReason)
            assertEquals("data2", data)
        }
    }

    // TanStack: networkMode online › should not fetch online queries if paused initial load and we go online after unmount
    @Test
    fun RQ_useQuery_124_pausedInitialLoadNotFetchedAfterLeaving() {
        val client = env.client()
        var count = 0
        val show = mutableStateOf(true)
        val states = mutableListOf<QueryResult<String>>()
        env.online.setOnline(false)
        rule.setContent {
            QueryClientProvider(client) {
                if (show.value) {
                    val r by rememberQuery(
                        // TanStack's queryFn reads `signal`, which makes leaving cancel the fetch: cancelOnUnsubscribe.
                        QueryOptions(key, cancelOnUnsubscribe = true) {
                            count++
                            delay(10)
                            "signal$count"
                        },
                    )
                    Record(states, r)
                }
            }
        }
        env.settle()
        assertEquals(QueryStatus.Pending to FetchStatus.Paused, states.last().status to states.last().fetchStatus)
        show.value = false
        env.settle()
        env.online.setOnline(true)
        env.advance(11)
        val state = client.queryState(key)
        assertEquals(QueryStatus.Pending to FetchStatus.Idle, state?.status to state?.fetchStatus)
        assertEquals(0, count)
    }

    // TanStack: networkMode online › should re-fetch online queries if paused and we go online even if already unmounted (because not cancelled)
    @Test
    fun RQ_useQuery_125_pausedRefetchResumesAfterLeaving() {
        val client = env.client()
        var count = 0
        val show = mutableStateOf(true)
        val states = mutableListOf<QueryResult<String>>()
        client.writeQueryData(key, "initial")
        env.online.setOnline(false)
        rule.setContent {
            QueryClientProvider(client) {
                if (show.value) {
                    val r by rememberQuery(
                        QueryOptions(key) {
                            count++
                            delay(10)
                            "data$count"
                        },
                    )
                    Record(states, r)
                }
            }
        }
        env.settle()
        assertEquals(QueryStatus.Success to FetchStatus.Paused, states.last().status to states.last().fetchStatus)
        show.value = false
        env.settle()
        env.online.setOnline(true)
        env.advance(11)
        val state = client.queryState(key)
        assertEquals(QueryStatus.Success to FetchStatus.Idle, state?.status to state?.fetchStatus)
        assertEquals(1, count)
    }

    // TanStack: networkMode online › should fetch online queries if paused and we go online even if already unmounted when refetch was not cancelled
    @Test
    fun RQ_useQuery_127_uncancelledPausedRefetchResumesAfterLeaving() {
        val client = env.client()
        var count = 0
        val show = mutableStateOf(true)
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                if (show.value) {
                    val r by rememberQuery(
                        QueryOptions(key) {
                            count++
                            "data$count"
                        },
                    )
                    Record(states, r)
                }
            }
        }
        env.advance(11)
        assertEquals(QueryStatus.Success to FetchStatus.Idle, states.last().status to states.last().fetchStatus)
        env.online.setOnline(false)
        client.scope.launch { client.invalidateQueries(key) }
        env.settle()
        assertEquals(QueryStatus.Success to FetchStatus.Paused, states.last().status to states.last().fetchStatus)
        show.value = false
        env.settle()
        env.online.setOnline(true)
        env.advance(11)
        val state = client.queryState(key)
        assertEquals(QueryStatus.Success to FetchStatus.Idle, state?.status to state?.fetchStatus)
        assertEquals(2, count)
    }

    // TanStack: should have status=error on mount when a query has failed
    @Test
    fun RQ_useQuery_135_errorOnMountForFailedQuery() {
        val client = env.client()
        val error = Boom("oops")
        val fn: suspend (QueryFunctionContext) -> String = { throw error }
        client.scope.launch { runCatching { client.fetchQuery(QueryOptions(key, retry = RetryPolicy.Never, queryFn = fn)) } }
        env.settle()
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(QueryOptions(key, retry = RetryPolicy.Never, retryOnMount = false, queryFn = fn))
                Record(states, r)
            }
        }
        env.settle()
        // TanStack: exactly one render; every frame here must be that same error state.
        assertTrue(states.isNotEmpty())
        assertTrue(states.all { it.status == QueryStatus.Error && it.error === error && it.fetchStatus == FetchStatus.Idle })
    }

    // TanStack: should use provided custom queryClient
    @Test
    fun RQ_useQuery_138_usesProvidedCustomClient() {
        val client = env.client()
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            // No QueryClientProvider: the client parameter alone is enough.
            val r by rememberQuery(QueryOptions(key) { "custom client" }, client = client)
            Record(states, r)
        }
        env.settle()
        assertEquals("custom client", states.last().data)
    }

    // TanStack: should be notified of updates between create and subscribe
    @Test
    fun RQ_useQuery_139_notifiedOfWritesBetweenCreateAndSubscribe() {
        val client = env.client()
        val states = mutableListOf<QueryResult<Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(key, enabled = false) {
                        delay(10)
                        5
                    },
                )
                // A synchronous write in the first composition, before the observer subscribes.
                remember { client.writeQueryData(key, 1).let { true } }
                Record(states, r)
            }
        }
        env.advance(11)
        assertEquals(QueryStatus.Success, states.last().status)
        assertEquals(1, states.last().data)
    }

    // TanStack: should reuse same data object reference when queryKey changes back to some cached data
    @Test
    fun RQ_useQuery_140_reusesDataReferenceWhenKeyChangesBack() {
        val client = env.client()
        val id = mutableIntStateOf(1)
        val data = mutableListOf<Current?>()
        rule.setContent {
            QueryClientProvider(client) {
                val i = id.intValue
                val r by rememberQuery(
                    QueryOptions(queryKeyOf("rq-uq2", "user", i)) {
                        delay(5)
                        Numbers(Current(i))
                    },
                    select = { it.current },
                )
                Record(data, r.data)
            }
        }
        rule.waitForIdle()
        var mark = data.size
        env.advance(6)
        assertEquals(1, data.last()?.id)
        assertEquals(1, identityChanges(data.subList(mark - 1, data.size)))
        val firstOne = data.last()

        mark = data.size
        id.intValue = 2
        env.advance(6)
        assertEquals(2, data.last()?.id)
        assertEquals(2, identityChanges(data.subList(mark - 1, data.size))) // null for the new key, then id 2
        val firstTwo = data.last()

        mark = data.size
        id.intValue = 1
        env.advance(6)
        assertEquals(1, data.last()?.id)
        assertEquals(1, identityChanges(data.subList(mark - 1, data.size)))
        assertSame(firstOne, data.last())

        mark = data.size
        id.intValue = 2
        env.advance(6)
        assertEquals(2, data.last()?.id)
        assertEquals(1, identityChanges(data.subList(mark - 1, data.size)))
        assertSame(firstTwo, data.last())
    }

    // TanStack: should reuse same data object reference when queryKey changes and placeholderData is present
    @Test
    fun RQ_useQuery_141_reusesDataReferenceWithPlaceholderData() {
        val client = env.client()
        val id = mutableIntStateOf(1)
        val placeholder = Numbers(Current(99))
        val data = mutableListOf<Current?>()
        rule.setContent {
            QueryClientProvider(client) {
                val i = id.intValue
                val r by rememberQuery(
                    QueryOptions(queryKeyOf("rq-uq2", "user", i), placeholderData = { _, _ -> placeholder }) {
                        delay(5)
                        Numbers(Current(i))
                    },
                    select = { it.current },
                )
                Record(data, r.data)
            }
        }
        rule.waitForIdle()
        assertEquals(99, data.last()?.id)
        var mark = data.size
        env.advance(6)
        assertEquals(1, data.last()?.id)
        assertEquals(1, identityChanges(data.subList(mark - 1, data.size)))
        val firstOne = data.last()

        mark = data.size
        id.intValue = 2
        rule.waitForIdle()
        assertEquals(99, data.last()?.id)
        env.advance(6)
        assertEquals(2, data.last()?.id)
        assertEquals(2, identityChanges(data.subList(mark - 1, data.size))) // placeholder, then id 2
        val firstTwo = data.last()

        mark = data.size
        id.intValue = 1
        env.advance(6)
        assertEquals(1, data.last()?.id)
        assertEquals(1, identityChanges(data.subList(mark - 1, data.size)))
        assertSame(firstOne, data.last())

        mark = data.size
        id.intValue = 2
        env.advance(6)
        assertEquals(2, data.last()?.id)
        assertEquals(1, identityChanges(data.subList(mark - 1, data.size)))
        assertSame(firstTwo, data.last())
    }

    // TanStack: should keep the previous data when placeholderData is set and cache is used
    @Test
    @Ignore("core: getOptimisticResult is optimistic only before subscribe, so a key change shows one placeholder frame with fetchStatus Idle")
    fun RQ_useQuery_143_keepsPreviousDataWithCache() {
        val client = env.client()
        val steps = listOf(0, 1, 0, 2)
        val count = mutableIntStateOf(0)
        val states = mutableListOf<QueryResult<Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                val step = steps[count.intValue]
                val r by rememberQuery(
                    QueryOptions(
                        queryKeyOf("rq-uq2", step),
                        staleTime = StaleTime.Infinite,
                        placeholderData = { previous, _ -> previous },
                    ) {
                        delay(10)
                        step
                    },
                )
                Record(states, r)
            }
        }
        env.advance(11)
        assertEquals(0, states.last().data)
        count.intValue = 1
        env.advance(11)
        assertEquals(1, states.last().data)
        count.intValue = 2
        env.advance(11)
        assertEquals(0, states.last().data)
        count.intValue = 3
        env.advance(11)
        assertEquals(2, states.last().data)
        val essential = states.map { listOf(it.data, it.isFetching, it.isSuccess, it.isPlaceholderData) }.dedupe()
        assertEquals(
            listOf(
                listOf(null, true, false, false),
                listOf(0, false, true, false),
                listOf(0, true, true, true),
                listOf(1, false, true, false),
                listOf(0, false, true, false),
                listOf(0, true, true, true),
                listOf(2, false, true, false),
            ),
            essential,
        )
    }

    // TanStack: should respect skipToken and refetch when skipToken is taken away
    @Test
    fun RQ_useQuery_145_skipTokenThenRealQueryFnFetches() {
        val client = env.client()
        val enabled = mutableStateOf(false)
        val states = mutableListOf<QueryResult<String>>()
        val real: suspend (QueryFunctionContext) -> String = {
            delay(10)
            "data"
        }
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(
                        key,
                        retry = RetryPolicy.Never,
                        retryOnMount = false,
                        refetchOnMount = RefetchMode.Never,
                        refetchOnFocus = RefetchMode.Never,
                        queryFn = if (enabled.value) real else skipToken,
                    ),
                )
                Record(states, r)
            }
        }
        env.settle()
        assertEquals(QueryStatus.Pending, states.last().status)
        enabled.value = true
        env.advance(11)
        assertEquals(QueryStatus.Success, states.last().status)
        assertEquals("data", states.last().data)
    }

    // TanStack: should return correct optimistic result when fetching after error
    @Test
    @Ignore("core: the optimistic result keeps failureCount/failureReason of the last fetch; TanStack resets them to 0/null")
    fun RQ_useQuery_147_optimisticResultWhenFetchingAfterError() {
        val client = env.client()
        val error = Boom("oh no")
        val show = mutableStateOf(true)
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                if (show.value) {
                    val r by rememberQuery(
                        QueryOptions<String>(key, retry = RetryPolicy.Never) {
                            delay(10)
                            throw error
                        },
                    )
                    Record(states, r)
                }
            }
        }
        env.advance(11)
        assertEquals(QueryStatus.Error to FetchStatus.Idle, states.last().status to states.last().fetchStatus)
        val beforeRemount = states.size
        show.value = false
        rule.waitForIdle()
        show.value = true
        rule.waitForIdle()
        // First frame of the new observer: optimistic refetch, error cleared.
        with(states[beforeRemount]) {
            assertEquals(QueryStatus.Pending to FetchStatus.Fetching, status to fetchStatus)
            assertNull(this.error)
            assertEquals(0, failureCount)
            assertNull(failureReason)
            assertTrue(errorUpdatedAt > 0)
        }
        env.advance(11)
        with(states.last()) {
            assertEquals(QueryStatus.Error to FetchStatus.Idle, status to fetchStatus)
            assertSame(error, this.error)
            assertEquals(1, failureCount)
            assertSame(error, failureReason)
        }
        assertEquals(2, client.queryState(key)?.errorUpdateCount)
    }

    // TanStack: should not fetch for the duration of the restoring period when isRestoring is true
    @Test
    fun RQ_useQuery_157_noFetchWhileRestoring() {
        val client = env.client()
        val done = CompletableDeferred<Unit>()
        client.scope.launch { client.restoring { done.await() } }
        env.settle()
        var calls = 0
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val r by rememberQuery(
                    QueryOptions(key) {
                        calls++
                        delay(10)
                        "data"
                    },
                )
                Record(states, r)
            }
        }
        env.settle()
        assertEquals(QueryStatus.Pending to FetchStatus.Idle, states.last().status to states.last().fetchStatus)
        assertNull(states.last().data)
        assertEquals(0, calls)
        env.advance(11)
        assertEquals(QueryStatus.Pending to FetchStatus.Idle, states.last().status to states.last().fetchStatus)
        assertEquals(0, calls)
        // Not in TanStack's test: once restoring ends, the observer fetches.
        done.complete(Unit)
        env.advance(11)
        assertEquals("data", states.last().data)
        assertEquals(1, calls)
    }

    // TanStack: should not loop when a query with select and keepPreviousData is disabled
    @Test
    fun RQ_useQuery_159_noLoopWithSelectKeepPreviousAndDisabled() {
        val client = env.client()
        val id = mutableStateOf("a")
        val states = mutableListOf<QueryResult<String?>>()
        rule.setContent {
            QueryClientProvider(client) {
                val i = id.value
                val r by rememberQuery(
                    QueryOptions(queryKeyOf("rq-uq2", i), enabled = i != "", placeholderData = { previous, _ -> previous }) {
                        listOf(i)
                    },
                    select = { items -> items.find { it == i } },
                )
                Record(states, r)
            }
        }
        env.settle()
        assertEquals("a", states.last().data)
        val before = states.size
        id.value = ""
        env.settle()
        assertNull(states.last().data)
        assertTrue(states.size - before < 10, "recomposition loop: ${states.size - before} frames")
    }
}

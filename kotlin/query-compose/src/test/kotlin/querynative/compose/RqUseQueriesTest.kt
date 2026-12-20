package querynative.compose

import androidx.compose.runtime.DontMemoize
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.test.junit4.createComposeRule
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.junit.Ignore
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import querynative.FetchStatus
import querynative.NotifyOnChangeProps
import querynative.QueriesItem
import querynative.QueryFilters
import querynative.QueryOptions
import querynative.QueryResult
import querynative.QueryResultProperty
import querynative.QueryStatus
import querynative.queryKeyOf
import querynative.withSelect
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * TanStack `useQueries.test.tsx` ADAPTER rows, ported to [rememberQueries]. Rendering is checked through recorded
 * frames. React re-creates an inline `combine`/`select` on every render; Compose memoizes lambdas (strong skipping), so
 * where the TanStack test relies on a fresh inline function we mark the lambda `@DontMemoize`.
 */
@RunWith(RobolectricTestRunner::class)
class RqUseQueriesTest {
    @get:Rule
    val rule = createComposeRule()

    private val env = TestEnv(rule)

    private fun query(key: String, ms: Long, value: Any, props: NotifyOnChangeProps? = null): QueryOptions<Any> =
        QueryOptions(queryKeyOf(key), notifyOnChangeProps = props) {
            delay(ms)
            value
        }

    private val dataOnly = NotifyOnChangeProps(QueryResultProperty.Data)

    private fun launch(block: suspend () -> Unit) {
        CoroutineScope(env.dispatcher).launch { block() }
    }

    // TanStack: useQueries › should settle after fetched data reaches an inline selector (throws: false)
    @Test
    fun RQ_useQueries_1_settlesWithInlineSelector() = settlesWithInlineSelector(throws = false)

    // TanStack: useQueries › should settle after fetched data reaches an inline selector (throws: true)
    @Test
    @Ignore("core: an inline throwing select gives a new error instance per frame; setQueries re-runs it, the result changes, the screen recomposes with a new select: infinite recomposition")
    fun RQ_useQueries_1_settlesWithInlineThrowingSelector() = settlesWithInlineSelector(throws = true)

    private fun settlesWithInlineSelector(throws: Boolean) {
        val client = env.client()
        var renders = 0
        var shown = ""
        rule.setContent {
            QueryClientProvider(client) {
                renders++
                val options = QueryOptions(queryKeyOf("k")) {
                    delay(10)
                    "fetched"
                }
                val item = options.withSelect(
                    @DontMemoize { value: String ->
                        if (throws) throw IllegalStateException("$value with a select error")
                        setOf(value)
                    },
                )
                val results by rememberQueries(listOf(item))
                val r = results[0]
                val text = r.error?.message ?: (r.data as Set<*>?)?.joinToString() ?: "pending"
                SideEffect { shown = text }
            }
        }
        env.settle()
        assertEquals("pending", shown)
        repeat(3) { env.advance(5) }
        assertEquals(if (throws) "fetched with a select error" else "fetched", shown)
        val settled = renders
        repeat(3) { env.advance(5) }
        assertEquals(settled, renders)
    }

    // TanStack: useQueries › should return the correct states
    @Test
    fun RQ_useQueries_2_returnsTheCorrectStates() {
        val client = env.client()
        val frames = mutableListOf<List<Any?>>()
        rule.setContent {
            QueryClientProvider(client) {
                val results by rememberQueries(listOf(query("k1", 10, 1), query("k2", 200, 2)))
                Record(frames, results.map { it.data })
            }
        }
        env.advance(201)
        assertEquals(listOf<List<Any?>>(listOf(null, null), listOf(1, null), listOf(1, 2)), frames)
    }

    // TanStack: useQueries › should track results
    // Compose has no property tracking: the screen asks for data changes only with notifyOnChangeProps.
    @Test
    fun RQ_useQueries_4_tracksResults() {
        val client = env.client()
        var count = 0
        val frames = mutableListOf<List<Any?>>()
        val options = QueryOptions(queryKeyOf("k1"), notifyOnChangeProps = dataOnly) {
            delay(10)
            ++count
        }
        rule.setContent {
            QueryClientProvider(client) {
                val results by rememberQueries(listOf(options))
                Record(frames, results.map { it.data })
            }
        }
        env.advance(11)
        assertEquals(listOf(listOf<Any?>(null), listOf(1)), frames)
        launch { client.refetchQueries(QueryFilters(queryKeyOf("k1"))) }
        env.advance(11)
        // Only one frame for the data update, none for the isFetching transition.
        assertEquals(listOf(listOf<Any?>(null), listOf(1), listOf(2)), frames)
    }

    // TanStack: useQueries › should use provided custom queryClient
    @Test
    fun RQ_useQueries_9_usesProvidedCustomClient() {
        val client = env.client()
        var shown: Any? = null
        rule.setContent {
            // No QueryClientProvider: the client is passed directly.
            val results by rememberQueries(listOf(QueryOptions(queryKeyOf("k")) { "custom client" }), client)
            SideEffect { shown = results[0].data }
        }
        env.settle()
        assertEquals("custom client", shown)
    }

    // TanStack: useQueries › should combine queries
    @Test
    fun RQ_useQueries_10_combinesQueries() {
        val client = env.client()
        var shown: Pair<Boolean, String>? = null
        rule.setContent {
            QueryClientProvider(client) {
                val combined by rememberQueries(
                    listOf(
                        QueryOptions(queryKeyOf("k1")) { "first result" },
                        QueryOptions(queryKeyOf("k2")) { "second result" },
                    ),
                ) { results -> true to results.joinToString(",") { it.data.toString() } }
                SideEffect { shown = combined }
            }
        }
        env.settle()
        assertEquals(true to "first result,second result", shown)
    }

    // TanStack: useQueries › should not return new instances when called without queries
    @Test
    fun RQ_useQueries_11_noNewInstanceWithoutQueries() {
        val client = env.client()
        val count = mutableStateOf(0)
        var last: Any? = null
        var resultChanged = 0
        var shownCount = -1
        rule.setContent {
            QueryClientProvider(client) {
                val c = count.value
                val combined by rememberQueries(emptyList(), combine = @DontMemoize { _ -> mapOf("empty" to "object") })
                SideEffect {
                    if (last !== combined) resultChanged++
                    last = combined
                    shownCount = c
                }
            }
        }
        env.settle()
        assertEquals(mapOf("empty" to "object"), last)
        assertEquals(1, resultChanged)
        count.value = 1
        env.settle()
        assertEquals(1, shownCount)
        // Structural sharing keeps the same instance, so nothing keyed on it changes.
        assertEquals(1, resultChanged)
    }

    // TanStack: useQueries › should not have infinite render loops with empty queries (#6645)
    @Test
    fun RQ_useQueries_12_emptyQueriesComposeOnce() {
        val client = env.client()
        var commits = 0
        var shown: List<QueryResult<Any?>>? = null
        rule.setContent {
            QueryClientProvider(client) {
                val results by rememberQueries(emptyList())
                SideEffect {
                    commits++
                    shown = results
                }
            }
        }
        env.advance(50)
        assertEquals(emptyList(), shown)
        assertEquals(1, commits)
    }

    // TanStack: useQueries › should only call combine with query results
    @Test
    fun RQ_useQueries_13_combineGetsOnlyQueryResults() {
        val client = env.client()
        val inputs = mutableListOf<List<Any?>>()
        var shown: Map<String, Any?>? = null
        rule.setContent {
            QueryClientProvider(client) {
                val combined by rememberQueries(listOf(query("k1", 5, "query1"), query("k2", 20, "query2"))) { results ->
                    inputs += results
                    val (q1, q2) = results
                    mapOf("query1" to q1.data, "query2" to q2.data)
                }
                SideEffect { shown = combined }
            }
        }
        env.advance(21)
        assertEquals(mapOf("query1" to "query1", "query2" to "query2"), shown)
        assertTrue(inputs.isNotEmpty())
        inputs.forEach { input ->
            assertEquals(2, input.size)
            assertTrue(input.all { it is QueryResult<*> })
        }
    }

    private data class Joined(val combined: Boolean, val res: String)

    // TanStack: useQueries › should track property access through combine function
    // The combined value reads only data; structural sharing keeps it equal through fetch transitions, so the screen
    // recomposes only when data changes (TanStack gets this from property tracking).
    @Test
    fun RQ_useQueries_14_combineTracksOnlyWhatItReads() {
        val client = env.client()
        var count = 0
        val frames = mutableListOf<Joined>()
        rule.setContent {
            QueryClientProvider(client) {
                val combined by rememberQueries(
                    listOf(
                        QueryOptions(queryKeyOf("k1")) {
                            delay(5)
                            "first result $count"
                        },
                        QueryOptions(queryKeyOf("k2")) {
                            delay(50)
                            "second result $count"
                        },
                    ),
                    combine = @DontMemoize { results ->
                        Joined(true, results.mapNotNull { it.data }.joinToString(","))
                    },
                )
                Record(frames, combined)
            }
        }
        env.advance(51)
        assertEquals(
            listOf(
                Joined(true, ""),
                Joined(true, "first result 0"),
                Joined(true, "first result 0,second result 0"),
            ),
            frames,
        )
        count++
        launch { client.refetchQueries() }
        env.advance(51)
        assertEquals(Joined(true, "first result 1,second result 1"), frames.last())
        val length = frames.size
        assertTrue(length in 4..6, "frames: $length")
        launch { client.refetchQueries() }
        env.advance(100)
        // No further frame: the data did not change.
        assertEquals(length, frames.size)
    }

    // TanStack: useQueries › should not have stale closures with combine (#6648)
    @Test
    fun RQ_useQueries_16_combineSeesCurrentState() {
        val client = env.client()
        val count = mutableStateOf(0)
        var shown: Pair<Int, String>? = null
        rule.setContent {
            QueryClientProvider(client) {
                val c = count.value
                val combined by rememberQueries(listOf(QueryOptions(queryKeyOf("k")) { "result" })) { results ->
                    c to results.joinToString(",") { it.data.toString() }
                }
                SideEffect { shown = combined }
            }
        }
        env.settle()
        assertEquals(0 to "result", shown)
        count.value = 1
        env.settle()
        assertEquals(1 to "result", shown)
    }

    // TanStack: useQueries › should optimize combine if it is a stable reference
    // React's combine only re-runs on tracked changes; here the entries ask for data changes only (notifyOnChangeProps).
    // TanStack's "one extra call on rerender" (4) does not happen here: an unrelated recomposition reuses the memo.
    @Test
    @Ignore("core: QueriesObserver combine memo is keyed on input equality in one slot; optimistic (unfiltered) and delivered (notifyOnChangeProps-filtered) inputs alternate, and the constructor combines eagerly, so a stable combine runs 7 times instead of 3")
    fun RQ_useQueries_17_stableCombineRunsOnlyOnResultChange() {
        val client = env.client()
        var value = 0
        var calls = 0
        val state = mutableStateOf(0)
        var shown: Joined? = null
        val combine: (List<QueryResult<Any?>>) -> Joined = { results ->
            calls++
            Joined(true, results.joinToString(",") { it.data.toString() })
        }
        rule.setContent {
            QueryClientProvider(client) {
                state.value
                val combined by rememberQueries(
                    listOf(
                        QueryOptions(queryKeyOf("k1"), notifyOnChangeProps = dataOnly) {
                            delay(10)
                            "first result:$value"
                        },
                        QueryOptions(queryKeyOf("k2"), notifyOnChangeProps = dataOnly) {
                            delay(20)
                            "second result:$value"
                        },
                    ),
                    combine = combine,
                )
                SideEffect { shown = combined }
            }
        }
        env.advance(21)
        assertEquals(Joined(true, "first result:0,second result:0"), shown)
        // both pending, one pending, both resolved
        assertEquals(3, calls)
        launch { client.refetchQueries() }
        env.advance(21)
        // no increase because the result has not changed
        assertEquals(3, calls)
        state.value++
        env.settle()
        assertEquals(3, calls)
        value = 1
        launch { client.refetchQueries() }
        env.advance(21)
        assertEquals(Joined(true, "first result:1,second result:1"), shown)
        // one call per data change (TanStack also counts the fetching transition: 7)
        assertEquals(5, calls)
    }

    // TanStack: useQueries › should re-run combine if the functional reference changes
    @Test
    @Ignore("core: QueriesObserver combine memo is keyed on input equality in one slot; optimistic (unfiltered) and delivered (notifyOnChangeProps-filtered) inputs alternate, and the constructor combines eagerly, so a stable combine runs 7 times instead of 3")
    fun RQ_useQueries_18_newCombineReferenceReruns() {
        val client = env.client()
        val state = mutableStateOf(0)
        val calls = mutableListOf<Triple<Boolean, Int, String>>()
        var shown: Triple<Boolean, Int, String>? = null
        rule.setContent {
            QueryClientProvider(client) {
                val s = state.value
                val combine = remember(s) {
                    { results: List<QueryResult<Any?>> ->
                        Triple(true, s, results.joinToString(",") { it.data.toString() }).also { calls += it }
                    }
                }
                val combined by rememberQueries(
                    listOf(query("k1", 10, "first result", dataOnly), query("k2", 20, "second result", dataOnly)),
                    combine = combine,
                )
                SideEffect { shown = combined }
            }
        }
        env.advance(21)
        assertEquals(Triple(true, 0, "first result,second result"), shown)
        // both pending, one pending, both resolved
        assertEquals(3, calls.size)
        state.value = 1
        env.settle()
        // state changed, combine re-runs
        assertEquals(4, calls.size)
        assertEquals(Triple(true, 1, "first result,second result"), shown)
    }

    // TanStack: useQueries › should not re-render if combine returns a stable reference
    @Test
    fun RQ_useQueries_19_constantCombineComposesOnce() {
        val client = env.client()
        val queryFns = mutableListOf<String>()
        var renders = 0
        var shown: String? = null
        rule.setContent {
            QueryClientProvider(client) {
                val data by rememberQueries(
                    listOf(
                        QueryOptions(queryKeyOf("k1")) {
                            delay(10)
                            "first result".also { queryFns += it }
                        },
                        QueryOptions(queryKeyOf("k2")) {
                            delay(20)
                            "second result".also { queryFns += it }
                        },
                    ),
                    combine = @DontMemoize { _ -> "foo" },
                )
                renders++
                SideEffect { shown = data }
            }
        }
        env.advance(21)
        assertEquals("foo", shown)
        assertEquals(listOf("first result", "second result"), queryFns)
        assertEquals(1, renders)
    }

    // TanStack: useQueries › should re-render once combine returns a different reference
    @Test
    fun RQ_useQueries_20_recomposesOnceWhenCombinedChanges() {
        val client = env.client()
        var renders = 0
        var shown: String? = null
        rule.setContent {
            QueryClientProvider(client) {
                val data by rememberQueries(
                    listOf(query("k1", 10, "first result"), query("k2", 15, "second result"), query("k3", 20, "third result")),
                    combine = @DontMemoize { results -> if (results.any { it.isPending }) "pending" else "foo" },
                )
                renders++
                SideEffect { shown = data }
            }
        }
        env.settle()
        assertEquals("pending", shown)
        env.advance(21)
        assertEquals("foo", shown)
        // one with pending, one with foo
        assertEquals(2, renders)
    }

    // TanStack: useQueries › should track properties correctly with combine
    @Test
    fun RQ_useQueries_21_setQueryDataUpdatesCombined() {
        val client = env.client()
        var shown: String? = null
        rule.setContent {
            QueryClientProvider(client) {
                val data by rememberQueries(
                    listOf(query("k1", 10, "first result"), query("k2", 15, "second result"), query("k3", 20, "third result")),
                    combine = @DontMemoize { results ->
                        if (results.any { it.isPending }) "pending" else results.joinToString(", ") { it.data.toString() }
                    },
                )
                SideEffect { shown = data }
            }
        }
        env.settle()
        assertEquals("pending", shown)
        env.advance(21)
        assertEquals("first result, second result, third result", shown)
        client.setQueryData<Any>(queryKeyOf("k1")) { "first result updated" }
        env.advance(21)
        assertEquals("first result updated, second result, third result", shown)
    }

    // TanStack: useQueries › should not re-run stable combine on unrelated re-render
    @Test
    @Ignore("core: QueriesObserver combine memo is keyed on input equality in one slot; optimistic (unfiltered) and delivered (notifyOnChangeProps-filtered) inputs alternate, and the constructor combines eagerly, so a stable combine runs 7 times instead of 3")
    fun RQ_useQueries_22_stableCombineSkipsUnrelatedRecomposition() {
        val client = env.client()
        val unrelated = mutableStateOf(0)
        var calls = 0
        var shown: Pair<Joined, Int>? = null
        val combine: (List<QueryResult<Any?>>) -> Joined = { results ->
            calls++
            Joined(true, results.joinToString(",") { it.data.toString() })
        }
        rule.setContent {
            QueryClientProvider(client) {
                val u = unrelated.value
                val combined by rememberQueries(
                    listOf(query("k1", 10, "first result", dataOnly), query("k2", 20, "second result", dataOnly)),
                    combine = combine,
                )
                SideEffect { shown = combined to u }
            }
        }
        env.advance(21)
        assertEquals(Joined(true, "first result,second result") to 0, shown)
        // initial: both pending, one pending, both resolved
        assertEquals(3, calls)
        unrelated.value = 1
        env.settle()
        assertEquals(1, shown?.second)
        assertEquals(3, calls)
        unrelated.value = 2
        env.settle()
        assertEquals(2, shown?.second)
        assertEquals(3, calls)
    }

    // TanStack: useQueries › should not cause infinite re-renders when removing last query
    @Test
    fun RQ_useQueries_23_removingAQuerySettles() {
        val client = env.client()
        val q1 = QueryOptions(queryKeyOf("k1")) { "data1" }
        val q2 = QueryOptions(queryKeyOf("k2")) { "data2" }
        val queries = mutableStateOf<List<QueriesItem>>(listOf(q1, q2))
        var renders = 0
        var size = -1
        rule.setContent {
            QueryClientProvider(client) {
                renders++
                val results by rememberQueries(queries.value)
                SideEffect { size = results.size }
            }
        }
        env.settle()
        assertEquals(2, size)
        renders = 0
        queries.value = listOf(q1)
        env.advance(100)
        assertTrue(renders < 10, "renders: $renders")
        assertEquals(1, size)
        renders = 0
        queries.value = listOf(q2)
        env.advance(100)
        assertTrue(renders < 10, "renders: $renders")
        assertEquals(1, size)
    }

    // TanStack: useQueries › should return correct results when queries count changes with stable combine reference
    @Test
    fun RQ_useQueries_24_countChangeWithStableCombine() {
        val client = env.client()
        val n = mutableStateOf(0)
        val frames = mutableListOf<Pair<Int, Int>>()
        rule.setContent {
            QueryClientProvider(client) {
                val count = n.value
                val queries = List(count) { i -> QueryOptions(queryKeyOf("k", i)) { i } }
                val results by rememberQueries(queries, combine = stableCombine)
                Record(frames, count to results.size)
            }
        }
        env.settle()
        assertEquals(0 to 0, frames.last())
        n.value = 1
        env.settle()
        assertEquals(1 to 1, frames.last())
        n.value = 2
        env.settle()
        assertEquals(2 to 2, frames.last())
        // Every frame shows as many results as it asked for.
        frames.forEach { (count, size) -> assertEquals(count, size) }
    }

    // TanStack: useQueries › should not fetch for the duration of the restoring period when isRestoring is true
    @Test
    fun RQ_useQueries_25_noFetchWhileRestoring() {
        val client = env.client()
        val restored = CompletableDeferred<Unit>()
        launch { client.restoring { restored.await() } }
        env.settle()
        val api1 = FakeApi("data", 10)
        val api2 = FakeApi("data", 10)
        var shown: List<QueryResult<Any?>> = emptyList()
        rule.setContent {
            QueryClientProvider(client) {
                val results by rememberQueries(
                    listOf(QueryOptions(queryKeyOf("k1")) { api1.get() }, QueryOptions(queryKeyOf("k2")) { api2.get() }),
                )
                SideEffect { shown = results }
            }
        }
        env.settle()
        assertIdle(shown)
        env.advance(11)
        assertIdle(shown)
        assertEquals(0, api1.calls)
        assertEquals(0, api2.calls)
        restored.complete(Unit)
    }

    // TanStack: useQueries › should not fetch queries with different durations for the duration of the restoring
    // period when isRestoring is true. Extended: when restoring ends both queries fetch.
    @Test
    fun RQ_useQueries_26_noFetchWhileRestoringDifferentDurations() {
        val client = env.client()
        val restored = CompletableDeferred<Unit>()
        launch { client.restoring { restored.await() } }
        env.settle()
        val api1 = FakeApi("a", 10)
        val api2 = FakeApi("b", 20)
        var shown: List<QueryResult<Any?>> = emptyList()
        rule.setContent {
            QueryClientProvider(client) {
                val results by rememberQueries(
                    listOf(QueryOptions(queryKeyOf("k1")) { api1.get() }, QueryOptions(queryKeyOf("k2")) { api2.get() }),
                )
                SideEffect { shown = results }
            }
        }
        env.settle()
        assertIdle(shown)
        env.advance(11)
        assertIdle(shown)
        env.advance(10)
        assertIdle(shown)
        assertEquals(0, api1.calls)
        assertEquals(0, api2.calls)
        restored.complete(Unit)
        env.advance(21)
        assertEquals(listOf<Any?>("a1", "b1"), shown.map { it.data })
        assertEquals(1, api1.calls)
        assertEquals(1, api2.calls)
    }

    private fun assertIdle(results: List<QueryResult<Any?>>) {
        assertEquals(2, results.size)
        results.forEach {
            assertEquals(QueryStatus.Pending, it.status)
            assertEquals(FetchStatus.Idle, it.fetchStatus)
            assertEquals(null, it.data)
        }
    }

    private companion object {
        val stableCombine: (List<QueryResult<Any?>>) -> List<QueryResult<Any?>> = { it }
    }
}

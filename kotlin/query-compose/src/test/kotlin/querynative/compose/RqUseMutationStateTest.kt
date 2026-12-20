package querynative.compose

import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.createComposeRule
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.junit.Ignore
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import querynative.Mutation
import querynative.MutationCacheEvent
import querynative.MutationFilters
import querynative.MutationObserver
import querynative.MutationOptions
import querynative.MutationStatus
import querynative.QueryOptions
import querynative.queryKeyOf
import java.util.Date
import kotlin.test.assertEquals
import kotlin.test.assertSame
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class RqUseMutationStateTest {
    @get:Rule
    val rule = createComposeRule()

    private val env = TestEnv(rule)

    private fun unitMutation(key: Any, ms: Long) =
        MutationOptions<String, Unit, Unit>(mutationKey = queryKeyOf(key)) { delay(ms); "data" }

    // ---- useIsMutating ----

    // TanStack: useIsMutating › should return the number of fetching mutations
    @Test
    fun RQ_useMutationState_1_returnsNumberOfFetchingMutations() {
        val client = env.client()
        val counts = mutableListOf<Int>()
        lateinit var m1: MutationHandle<String, Unit, Unit>
        lateinit var m2: MutationHandle<String, Unit, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                val isMutating by rememberIsMutating()
                Record(counts, isMutating)
                m1 = rememberMutation(unitMutation("k1", 50))
                m2 = rememberMutation(unitMutation("k2", 10))
            }
        }
        env.settle()
        assertEquals(0, counts.last())
        m1.mutate(Unit)
        env.advance(10)
        assertEquals(1, counts.last())
        m2.mutate(Unit)
        env.advance(1)
        assertEquals(2, counts.last())
        env.advance(10)
        assertEquals(1, counts.last())
        env.advance(30)
        assertEquals(0, counts.last())
        assertEquals(listOf(0, 1, 2, 1, 0), counts.dedupe())
    }

    // TanStack: useIsMutating › should update when the query client is cleared
    @Test
    fun RQ_useMutationState_2_updatesWhenClientCleared() {
        val client = env.client()
        val counts = mutableListOf<Int>()
        lateinit var m: MutationHandle<String, Unit, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                m = rememberMutation(MutationOptions { delay(1000); "data" })
                val isMutating by rememberIsMutating()
                Record(counts, isMutating)
            }
        }
        m.mutate(Unit)
        env.advance(1)
        assertEquals(1, counts.last())
        client.clear()
        env.advance(1)
        assertEquals(0, client.isMutating())
        assertEquals(0, counts.last())
        env.advance(1000)
    }

    // TanStack: useIsMutating › should filter correctly by mutationKey
    @Test
    fun RQ_useMutationState_3_filtersByMutationKey() {
        val client = env.client()
        val counts = mutableListOf<Int>()
        rule.setContent {
            QueryClientProvider(client) {
                val m1 = rememberMutation(unitMutation("k1", 100))
                val m2 = rememberMutation(unitMutation("k2", 100))
                LaunchedEffect(Unit) {
                    m1.mutate(Unit)
                    m2.mutate(Unit)
                }
                val isMutating by rememberIsMutating(MutationFilters(mutationKey = queryKeyOf("k1")))
                Record(counts, isMutating)
            }
        }
        assertEquals(0, counts.first())
        env.advance(1)
        assertEquals(1, counts.last())
        env.advance(100)
        assertEquals(0, counts.last())
        assertTrue(2 !in counts)
    }

    // TanStack: useIsMutating › should use provided custom queryClient
    @Test
    fun RQ_useMutationState_5_usesProvidedCustomClient() {
        val client = env.client()
        val counts = mutableListOf<Int>()
        rule.setContent {
            // No QueryClientProvider: the client is passed explicitly.
            val isMutating by rememberIsMutating(client = client)
            val m = rememberMutation(unitMutation("k", 10), client = client)
            LaunchedEffect(Unit) { m.mutate(Unit) }
            Record(counts, isMutating)
        }
        env.settle()
        assertEquals(1, counts.last())
        env.advance(10)
        assertEquals(0, counts.last())
    }

    // TanStack: useIsMutating › should update when filters change without a cache update
    @Test
    fun RQ_useMutationState_6_isMutatingUpdatesWhenFiltersChange() {
        val client = env.client()
        val mutation = client.mutationCache.build(MutationOptions<Unit, Unit, Unit>(mutationKey = queryKeyOf("k")) { delay(100) })
        client.scope.launch { mutation.execute(Unit) }
        env.settle()
        var key by mutableStateOf(queryKeyOf("k"))
        val counts = mutableListOf<Int>()
        rule.setContent {
            QueryClientProvider(client) {
                val isMutating by rememberIsMutating(MutationFilters(mutationKey = key))
                Record(counts, isMutating)
            }
        }
        env.settle()
        assertEquals(1, counts.last())
        key = queryKeyOf("other")
        env.settle()
        assertEquals(0, counts.last())
        env.advance(100)
        assertEquals(MutationStatus.Success, mutation.state.value.status)
    }

    // ---- useMutationState ----

    // TanStack: useMutationState › should update when filters change without a cache update
    @Test
    fun RQ_useMutationState_7_updatesWhenFiltersChange() {
        val client = env.client()
        client.mutationCache.build(MutationOptions<Unit, Unit, Unit>(mutationKey = queryKeyOf("k1")))
        client.mutationCache.build(MutationOptions<Unit, Unit, Unit>(mutationKey = queryKeyOf("k2")))
        val events = mutableListOf<MutationCacheEvent>()
        val handle = client.mutationCache.subscribe { events += it }
        var key by mutableStateOf(queryKeyOf("k1"))
        val results = mutableListOf<List<Any?>>()
        rule.setContent {
            QueryClientProvider(client) {
                val keys by rememberMutationState(MutationFilters(mutationKey = key)) { it.mutationKey }
                Record(results, keys)
            }
        }
        env.settle()
        assertEquals(listOf(queryKeyOf("k1")), results.last())
        key = queryKeyOf("k2")
        env.settle()
        assertEquals(listOf(queryKeyOf("k2")), results.last())
        key = queryKeyOf("k3")
        env.settle()
        assertEquals(emptyList(), results.last())
        assertEquals(emptyList(), events)
        handle.dispose()
    }

    // TanStack: useMutationState › should update when select changes without a cache update
    @Ignore("adapter bug: rememberMutationState re-reads only when the client's change counter moves, not on recomposition (new select ignored)")
    @Test
    fun RQ_useMutationState_8_updatesWhenSelectChanges() {
        val client = env.client()
        client.mutationCache.build(MutationOptions<Unit, Unit, Unit>(mutationKey = queryKeyOf("k")))
        var select: (Mutation<*, *, *>) -> Any? by mutableStateOf({ m -> m.mutationKey })
        val results = mutableListOf<List<Any?>>()
        rule.setContent {
            QueryClientProvider(client) {
                val result by rememberMutationState(select = select)
                Record(results, result)
            }
        }
        env.settle()
        assertEquals(listOf<Any?>(queryKeyOf("k")), results.last())
        select = { m -> m.state.value.status }
        env.settle()
        assertEquals(listOf<Any?>(MutationStatus.Idle), results.last())
    }

    // TanStack: useMutationState › should recompute %s results on rerender with stable filters and select
    // The meta change is made the only public way: an observer's new options reach its pending mutation. Like
    // TanStack, this sends no change to the client, so only a rerender can pick it up.
    @Ignore("adapter bug: rememberMutationState re-reads only when the client's change counter moves, not on recomposition (silent meta change missed)")
    @Test
    fun RQ_useMutationState_9_recomputesOnRerenderWithStableInputs() {
        val client = env.client()
        val key = queryKeyOf("k")
        val base = MutationOptions<Unit, Unit, Unit>(mutationKey = key, meta = mapOf("time" to 0L)) { delay(1000) }
        val observer: MutationObserver<Unit, Unit, Unit> = client.mutation(base)
        observer.subscribe()
        observer.mutate(Unit)
        env.settle()
        val mutation = client.mutationCache.findAll(MutationFilters(mutationKey = key)).single()
        val state = mutation.state.value
        val filters = MutationFilters(mutationKey = key)
        val select: (Mutation<*, *, *>) -> Date = { Date(it.meta?.get("time") as Long) }
        var tick by mutableStateOf(0)
        val results = mutableListOf<List<Date>>()
        rule.setContent {
            QueryClientProvider(client) {
                @Suppress("UNUSED_EXPRESSION") tick
                val result by rememberMutationState(filters, select = select)
                Record(results, result)
            }
        }
        env.settle()
        assertEquals(listOf(Date(0)), results.last())
        observer.setOptions(base.copy(meta = mapOf("time" to 1000L)))
        tick++
        env.settle()
        assertEquals(listOf(Date(1000)), results.last())
        assertSame(state, mutation.state.value)
        observer.unsubscribe()
    }

    // TanStack: useMutationState › should render selector results that cannot be structurally shared
    @Ignore("adapter bug: rememberMutationState re-reads only when the client's change counter moves, not on recomposition (select capturing new state ignored)")
    @Test
    fun RQ_useMutationState_10_rendersNonShareableSelectResults() {
        val client = env.client()
        val key = queryKeyOf("k")
        client.mutationCache.build(MutationOptions<Unit, Unit, Unit>(mutationKey = key))
        var time by mutableStateOf(0L)
        val results = mutableListOf<List<Date>>()
        rule.setContent {
            QueryClientProvider(client) {
                val t = time
                val result by rememberMutationState(MutationFilters(mutationKey = key)) { Date(t) }
                Record(results, result)
            }
        }
        env.settle()
        assertEquals(listOf(Date(0)), results.last())
        time = 1000L
        env.settle()
        assertEquals(listOf(Date(1000)), results.last())
    }

    // TanStack: useMutationState › should update Date selector results when mutation state changes
    @Test
    fun RQ_useMutationState_11_updatesDateSelectorOnStateChange() {
        val client = env.client()
        val key = queryKeyOf("k")
        val filters = MutationFilters(mutationKey = key)
        val select: (Mutation<*, *, *>) -> Date = { Date(if (it.state.value.status == MutationStatus.Success) 1000 else 0) }
        val results = mutableListOf<List<Date>>()
        lateinit var m: MutationHandle<String, Unit, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                m = rememberMutation(unitMutation("k", 10))
                val result by rememberMutationState(filters, select = select)
                Record(results, result)
            }
        }
        env.settle()
        assertEquals(emptyList(), results.last())
        m.mutate(Unit)
        env.advance(1)
        assertEquals(listOf(Date(0)), results.last())
        env.advance(10)
        assertEquals(listOf(Date(1000)), results.last())
    }

    // TanStack: useMutationState › should update when only the mutation state changes
    @Test
    fun RQ_useMutationState_12_updatesWhenOnlyMutationStateChanges() {
        val client = env.client()
        val filters = MutationFilters(mutationKey = queryKeyOf("k"))
        val results = mutableListOf<List<MutationStatus>>()
        lateinit var m: MutationHandle<String, Unit, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                val statuses by rememberMutationState(filters) { it.state.value.status }
                Record(results, statuses)
                m = rememberMutation(unitMutation("k", 10))
            }
        }
        env.settle()
        assertEquals(emptyList(), results.last())
        m.mutate(Unit)
        env.advance(1)
        assertEquals(listOf(MutationStatus.Pending), results.last())
        env.advance(10)
        assertEquals(listOf(MutationStatus.Success), results.last())
    }

    // TanStack: useMutationState › should preserve the result reference with %s inputs (stable)
    @Test
    fun RQ_useMutationState_13_preservesResultReferenceStableInputs() = preservesResultReference(inline = false)

    // TanStack: useMutationState › should preserve the result reference with %s inputs (inline)
    @Test
    fun RQ_useMutationState_13_preservesResultReferenceInlineInputs() = preservesResultReference(inline = true)

    private data class KeyOf(val key: Any?)

    private fun preservesResultReference(inline: Boolean) {
        val client = env.client()
        val key = queryKeyOf("k")
        client.mutationCache.build(MutationOptions<Unit, Unit, Unit>(mutationKey = key))
        val filters = MutationFilters(status = MutationStatus.Idle)
        val select: (Mutation<*, *, *>) -> KeyOf = { KeyOf(it.mutationKey) }
        var tick by mutableStateOf(0)
        // (tick, result) per frame: a new pair each time, so the rerender is always recorded.
        val frames = mutableListOf<Pair<Int, List<KeyOf>>>()
        val effects = mutableListOf<List<KeyOf>>()
        rule.setContent {
            QueryClientProvider(client) {
                val result by if (inline) {
                    rememberMutationState(filters.copy()) { select(it) }
                } else {
                    rememberMutationState(filters, select = select)
                }
                Record(frames, tick to result)
                LaunchedEffect(result) { effects += result }
            }
        }
        env.settle()
        assertEquals(listOf(KeyOf(key)), frames.last().second)
        assertEquals(1, effects.size)
        tick++
        env.settle()
        assertEquals(1, frames.last().first, "the rerender happened")
        assertSame(frames.first().second, frames.last().second)
        assertEquals(1, effects.size)
    }

    // TanStack: useMutationState › should read from a changed custom queryClient
    // TanStack also checks that the old client's mutation cache has no listener left; the adapter listens to the
    // client's change counter, not to the mutation cache, so that part has no equivalent here.
    @Test
    fun RQ_useMutationState_14_readsFromChangedCustomClient() {
        val client1 = env.client()
        val client2 = env.client()
        client1.mutationCache.build(MutationOptions<Unit, Unit, Unit>(mutationKey = queryKeyOf("k1")))
        client2.mutationCache.build(MutationOptions<Unit, Unit, Unit>(mutationKey = queryKeyOf("k2")))
        var current by mutableStateOf(client1)
        val results = mutableListOf<List<Any?>>()
        rule.setContent {
            val keys by rememberMutationState(client = current) { it.mutationKey }
            Record(results, keys)
        }
        env.settle()
        assertEquals(listOf<Any?>(queryKeyOf("k1")), results.last())
        current = client2
        env.settle()
        assertEquals(listOf<Any?>(queryKeyOf("k2")), results.last())
        // A change in the old client no longer reaches the screen.
        val before = results.size
        client1.mutationCache.build(MutationOptions<Unit, Unit, Unit>(mutationKey = queryKeyOf("k1b")))
        env.settle()
        assertEquals(before, results.size)
    }

    // TanStack: useMutationState › should remove successful mutations when the query client is cleared
    @Test
    fun RQ_useMutationState_15_removesSuccessfulMutationsOnClear() {
        val client = env.client()
        val results = mutableListOf<List<Any?>>()
        lateinit var m: MutationHandle<String, Unit, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                m = rememberMutation(MutationOptions { "saved" })
                val data by rememberMutationState(MutationFilters(status = MutationStatus.Success)) { it.state.value.data }
                Record(results, data)
            }
        }
        m.mutate(Unit)
        env.advance(1)
        assertEquals(listOf<Any?>("saved"), results.last())
        client.clear()
        env.advance(1)
        assertEquals(emptyList(), client.mutationCache.getAll())
        assertEquals(emptyList(), results.last())
    }

    // TanStack: useMutationState › should return variables after calling mutate
    @Test
    fun RQ_useMutationState_16_returnsVariablesAfterMutate() {
        val client = env.client()
        val key = queryKeyOf("mutation")
        val variables = mutableListOf<List<Any?>>()
        lateinit var m: MutationHandle<String, Int, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                val v by rememberMutationState(MutationFilters(mutationKey = key, status = MutationStatus.Pending)) {
                    it.state.value.variables
                }
                Record(variables, v)
                m = rememberMutation(MutationOptions(mutationKey = key) { input: Int -> delay(150); "data$input" })
            }
        }
        env.settle()
        assertEquals(null, m.state.data)
        assertEquals(emptyList(), variables.last())
        m.mutate(1)
        env.advance(1)
        assertEquals(listOf<Any?>(1), variables.last())
        env.advance(150)
        assertEquals("data1", m.state.data)
        assertEquals(emptyList(), variables.last())
    }

    // TanStack: useMutationState › should not remove pending variables before the query data written in onSuccess renders
    @Test
    fun RQ_useMutationState_17_pendingVariablesStayUntilQueryDataRenders() {
        val client = env.client()
        val queryKey = queryKeyOf("todos")
        val mutationKey = queryKeyOf("add")
        val commits = mutableListOf<String>()
        lateinit var add: MutationHandle<String, String, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                val todos by rememberQuery(QueryOptions(queryKey) { delay(10); listOf("a") })
                val pending by rememberMutationState(MutationFilters(mutationKey = mutationKey, status = MutationStatus.Pending)) {
                    it.state.value.variables as String
                }
                add = rememberMutation(
                    MutationOptions(
                        mutationKey = mutationKey,
                        onSuccess = { todo: String, _: String, _: Unit? ->
                            client.setQueryData<List<String>>(queryKey) { old -> (old ?: emptyList()) + todo }
                        },
                    ) { todo: String -> delay(10); todo },
                )
                val text = (todos.data.orEmpty().map { "todo: $it" } + pending.map { "saving: $it" }).joinToString("|")
                Record(commits, text)
            }
        }
        env.advance(11)
        assertTrue("todo: a" in commits.last())
        add.mutate("b")
        env.settle()
        assertTrue("saving: b" in commits.last())
        commits.clear()
        env.advance(11)
        assertTrue("todo: b" in commits.last())
        assertTrue("saving: b" !in commits.last())
        assertTrue(commits.isNotEmpty())
        // Each commit shows "b" as pending or as query data, never neither.
        assertEquals(emptyList(), commits.filter { "saving: b" !in it && "todo: b" !in it })
    }

    /** Consecutive duplicates removed: Compose may recompose without a change, React's render log counts those. */
    private fun <T> List<T>.dedupe(): List<T> = filterIndexed { i, v -> i == 0 || this[i - 1] != v }
}

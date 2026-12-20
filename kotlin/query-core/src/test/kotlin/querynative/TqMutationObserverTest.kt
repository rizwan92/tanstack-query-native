package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds

/**
 * Ports of TanStack `mutationObserver.test.tsx` (commit 40991b1). A [MutationObserver]'s subscription is a collector
 * of its `state` flow.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class TqMutationObserverTest {

    @Test
    fun TQ_mutationObserver_3_resubscribingFollowsTheInFlightMutation() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, Unit> { delay(20); it })
        val first = backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { observer.state.collect { } }
        observer.mutate("input")
        first.cancel()
        val seen = record(observer.state)
        advance(20)
        assertTrue(observer.state.value.isSuccess)
        assertEquals("input", observer.state.value.data)
        assertEquals(1, seen.size - 1) // one change after the current value
        assertEquals("input", seen.last().data)
    }

    @Test
    fun TQ_mutationObserver_4_resubscribingSeesAMutationThatSettledMeanwhile() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, Unit> { delay(20); it })
        val first = backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { observer.state.collect { } }
        observer.mutate("input")
        first.cancel()
        advance(20)
        val seen = record(observer.state)
        assertTrue(seen.first().isSuccess)
        assertEquals("input", seen.first().data)
    }

    @Test
    fun TQ_mutationObserver_6_newMutationKeyResetsTheObserver() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, Unit>(mutationKey = queryKeyOf("m", "1")) { delay(5); it })
        observer.mutate("input")
        advance(5)
        assertTrue(observer.state.value.isSuccess)
        assertEquals("input", observer.state.value.data)
        observer.setOptions(MutationOptions(mutationKey = queryKeyOf("m", "2")))
        assertTrue(observer.state.value.isIdle)
    }

    private class Settled(val data: Int?, val error: Throwable?, val variables: Int)

    @Test
    fun TQ_mutationObserver_18_mutateInsideOnSuccessKeepsTheFirstOnSettled() = runTest {
        val client = testClient()
        val first = mutableListOf<Settled>()
        val second = mutableListOf<Settled>()
        val observer = client.mutation(MutationOptions<Int, Int, Unit> { it })
        observer.mutate(
            1,
            onSuccess = { _, _, _ -> observer.mutate(2, onSettled = { d, e, v, _ -> second += Settled(d, e, v) }) },
            onSettled = { d, e, v, _ -> first += Settled(d, e, v) },
        )
        advanceUntilIdle()
        assertEquals(listOf(Triple(1, null, 1)), first.map { Triple(it.data, it.error, it.variables) })
        assertEquals(listOf(Triple(2, null, 2)), second.map { Triple(it.data, it.error, it.variables) })
    }

    @Test
    fun TQ_mutationObserver_19_mutateInsideOnErrorKeepsTheFirstOnSettled() = runTest {
        val client = testClient()
        val error = Boom("error")
        val first = mutableListOf<Settled>()
        val second = mutableListOf<Settled>()
        val observer = client.mutation(MutationOptions<Int, Int, Unit> { if (it == 1) throw error else it })
        observer.mutate(
            1,
            onError = { _, _, _ -> observer.mutate(2, onSettled = { d, e, v, _ -> second += Settled(d, e, v) }) },
            onSettled = { d, e, v, _ -> first += Settled(d, e, v) },
        )
        advanceUntilIdle()
        assertEquals(listOf(Triple(null, error, 1)), first.map { Triple(it.data, it.error, it.variables) })
        assertEquals(listOf(Triple(2, null, 2)), second.map { Triple(it.data, it.error, it.variables) })
    }

    // ---- Wave 2 ----

    /** A running mutation is found through `isMutating` with a meta predicate (finished ones are Wave 3). */
    @Test
    fun TQ_mutationObserver_11_newMetaReachesAPendingMutation() = runTest {
        val client = testClient()
        var metaInHook: QueryMeta? = null
        fun options(meta: QueryMeta) = MutationOptions<String, String, Unit>(meta = meta, onSuccess = { _, _, _ -> metaInHook = this.meta }) {
            delay(20)
            it
        }
        val observer = client.mutation(options(mapOf("a" to 1)))
        observer.mutate("input")
        advance(5)
        assertEquals(1, client.isMutating(MutationFilters(predicate = { it.meta == mapOf("a" to 1) })))
        observer.setOptions(options(mapOf("a" to 2)))
        assertEquals(1, client.isMutating(MutationFilters(predicate = { it.meta == mapOf("a" to 2) })))
        advance(20)
        assertEquals("input", observer.state.value.data)
        assertEquals(mapOf("a" to 2), metaInHook)
    }

    // ---- Wave 3: mutation cache, gcTime and events ----

    @Test
    fun TQ_mutationObserver_2_unsubscribeLetsTheMutationBeCollected() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, Unit>(gcTime = 10.milliseconds) { delay(5); it })
        observer.subscribe()
        observer.mutate("input")
        advance(5)
        assertEquals(1, client.mutationCache.findAll().size)
        observer.unsubscribe()
        advance(10)
        assertTrue(client.mutationCache.findAll().isEmpty())
    }

    @Test
    fun TQ_mutationObserver_5_resetLetsTheMutationBeCollected() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, Unit>(gcTime = 10.milliseconds) { delay(5); it })
        observer.subscribe()
        observer.mutate("input")
        advance(5)
        assertEquals(1, client.mutationCache.findAll().size)
        observer.reset()
        advance(10)
        assertTrue(client.mutationCache.findAll().isEmpty())
        observer.unsubscribe()
    }

    @Test
    fun TQ_mutationObserver_7_newKeyLeavesTheExistingMutationAlone() = runTest {
        val client = testClient()
        val k1 = queryKeyOf("mo", 7, "1")
        val observer = client.mutation(MutationOptions<String, String, Unit>(mutationKey = k1) { delay(5); it })
        observer.subscribe()
        observer.mutate("input")
        advance(5)
        val before = client.mutationCache.find(MutationFilters(mutationKey = k1))!!
        assertEquals(MutationStatus.Success, before.state.value.status)
        observer.setOptions(MutationOptions(mutationKey = queryKeyOf("mo", 7, "2")))
        val after = client.mutationCache.find(MutationFilters(mutationKey = k1))!!
        assertEquals(k1, after.mutationKey)
        assertEquals("input", after.state.value.data)
        observer.unsubscribe()
    }

    @Test
    fun TQ_mutationObserver_8_newMetaLeavesASucceededMutationAlone() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, Unit>(meta = mapOf("a" to 1)) { delay(5); it })
        observer.subscribe()
        observer.mutate("input")
        advance(5)
        observer.setOptions(MutationOptions(meta = mapOf("a" to 2)))
        val m = client.mutationCache.find(MutationFilters())!!
        assertEquals(mapOf("a" to 1), m.meta)
        assertEquals(MutationStatus.Success, m.state.value.status)
        assertEquals("input", m.state.value.data)
        observer.unsubscribe()
    }

    @Test
    fun TQ_mutationObserver_9_eachMutationKeepsTheMetaItRanWith() = runTest {
        val client = testClient()
        val fn: suspend MutationFunctionContext.(String) -> String = { delay(5); it }
        val observer = client.mutation(MutationOptions<String, String, Unit>(meta = mapOf("a" to 1), mutationFn = fn))
        observer.subscribe()
        observer.mutate("input")
        advance(5)
        observer.setOptions(MutationOptions(meta = mapOf("a" to 2), mutationFn = fn))
        observer.mutate("input")
        advance(5)
        val all = client.mutationCache.findAll()
        assertEquals(listOf<Map<String, Any?>?>(mapOf("a" to 1), mapOf("a" to 2)), all.map { it.meta })
        assertTrue(all.all { it.state.value.status == MutationStatus.Success && it.state.value.data == "input" })
        observer.unsubscribe()
    }

    @Test
    fun TQ_mutationObserver_10_newMetaLeavesAFailedMutationAlone() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, Unit>(meta = mapOf("a" to 1)) { delay(5); throw Boom("err") })
        observer.subscribe()
        observer.mutate("input")
        advance(5)
        observer.setOptions(MutationOptions(meta = mapOf("a" to 2)))
        val m = client.mutationCache.find(MutationFilters())!!
        assertEquals(mapOf("a" to 1), m.meta)
        assertEquals(MutationStatus.Error, m.state.value.status)
        observer.unsubscribe()
    }

    @Test
    fun TQ_mutationObserver_16_sameOptionsSendNoOptionsEvent() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, Unit> { it })
        observer.subscribe()
        val events = mutableListOf<MutationCacheEvent>()
        client.mutationCache.subscribe { events += it }
        observer.setOptions(MutationOptions(mutationFn = observer.options.mutationFn))
        assertTrue(events.none { it is MutationCacheEvent.ObserverOptionsUpdated })
        observer.unsubscribe()
    }

    @Test
    fun TQ_mutationObserver_17_constructionIsSilentNewOptionsNotify() = runTest {
        val client = testClient()
        val events = mutableListOf<MutationCacheEvent>()
        client.mutationCache.subscribe { events += it }
        val fn: suspend MutationFunctionContext.(String) -> String = { it }
        val observer = client.mutation(MutationOptions<String, String, Unit>(mutationFn = fn))
        assertTrue(events.isEmpty())
        observer.setOptions(MutationOptions(mutationFn = fn, meta = mapOf("a" to 1)))
        assertEquals(listOf<MutationCacheEvent>(MutationCacheEvent.ObserverOptionsUpdated(null, observer)), events)
        assertNull(events.single().mutation)
    }
}

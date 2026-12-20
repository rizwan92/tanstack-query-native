package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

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
}

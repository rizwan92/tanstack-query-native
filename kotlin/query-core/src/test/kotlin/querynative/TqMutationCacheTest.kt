package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/** Ports of TanStack `mutationCache.test.tsx` (commit 40991b1). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqMutationCacheTest {

    @Test
    fun TQ_mutationCache_7_optionOnMutateRunsSynchronously() = runTest {
        val client = testClient()
        val states = mutableListOf<String>()
        client.mutation(
            MutationOptions<Int, String, String>(mutationKey = queryKeyOf("m"), onMutate = { states += "onMutate"; "context" }) { delay(10); 5 },
        ).mutate("vars")
        assertEquals(listOf("onMutate"), states)
    }

    // ---- Wave 3: MutationCache API, callbacks and gcTime ----

    private data class Call(val hook: String, val args: List<Any?>, val mutation: Mutation<*, *, *>, val ctx: MutationFunctionContext)

    private fun recordingCache(calls: MutableList<Call>) = MutationCache(
        onSuccess = { d, v, c, m -> calls += Call("onSuccess", listOf(d, v, c), m, this) },
        onError = { e, v, c, m -> calls += Call("onError", listOf(e, v, c), m, this) },
        onSettled = { d, e, v, c, m -> calls += Call("onSettled", listOf(d, e, v, c), m, this) },
    )

    @Test
    fun TQ_mutationCache_1_cacheOnErrorAndOnSettledRunOnAnError() = runTest {
        val calls = mutableListOf<Call>()
        val client = testClient(mutationCache = recordingCache(calls))
        val k = queryKeyOf("mc", 1)
        val error = Boom("error")
        val observer = client.mutation(MutationOptions<String, String, String>(mutationKey = k, onMutate = { "result" }) { delay(10); throw error })
        observer.mutate("vars")
        advance(10)
        val mutation = client.mutationCache.getAll().single()
        assertEquals(listOf("onError", "onSettled"), calls.map { it.hook })
        assertEquals(listOf<Any?>(error, "vars", "result"), calls[0].args)
        assertEquals(listOf<Any?>(null, error, "vars", "result"), calls[1].args)
        calls.forEach {
            assertSame(mutation, it.mutation)
            assertSame(client, it.ctx.client)
            assertNull(it.ctx.meta)
            assertEquals(k, it.ctx.mutationKey)
        }
    }

    @Test
    fun TQ_mutationCache_2_errorCallbacksAreAwaited() = runTest {
        val states = mutableListOf<Int>()
        val cache = MutationCache(
            onError = { _, _, _, _ -> delay(10); states += 1; states += 2 },
            onSettled = { _, _, _, _, _ -> delay(10); states += 5; states += 6 },
        )
        val client = testClient(mutationCache = cache)
        client.mutation(
            MutationOptions<String, String, Unit>(
                mutationKey = queryKeyOf("mc", 2),
                onError = { _, _, _ -> delay(10); states += 3; states += 4 },
                onSettled = { _, _, _, _ -> delay(10); states += 7; states += 8 },
            ) { delay(10); throw Boom("error") },
        ).mutate("vars")
        advance(50)
        assertEquals(listOf(1, 2, 3, 4, 5, 6, 7, 8), states)
    }

    @Test
    fun TQ_mutationCache_3_cacheOnSuccessAndOnSettledRunOnSuccess() = runTest {
        val calls = mutableListOf<Call>()
        val client = testClient(mutationCache = recordingCache(calls))
        val k = queryKeyOf("mc", 3)
        client.mutation(MutationOptions<Map<String, Int>, String, String>(mutationKey = k, onMutate = { "result" }) { delay(10); mapOf("data" to 5) })
            .mutate("vars")
        advance(10)
        val mutation = client.mutationCache.getAll().single()
        assertEquals(listOf("onSuccess", "onSettled"), calls.map { it.hook })
        assertEquals(listOf<Any?>(mapOf("data" to 5), "vars", "result"), calls[0].args)
        assertEquals(listOf<Any?>(mapOf("data" to 5), null, "vars", "result"), calls[1].args)
        calls.forEach {
            assertSame(mutation, it.mutation)
            assertEquals(k, it.ctx.mutationKey)
        }
    }

    @Test
    fun TQ_mutationCache_4_successCallbacksAreAwaited() = runTest {
        val states = mutableListOf<Int>()
        val cache = MutationCache(
            onSuccess = { _, _, _, _ -> delay(10); states += 1; states += 2 },
            onSettled = { _, _, _, _, _ -> delay(10); states += 5; states += 6 },
        )
        val client = testClient(mutationCache = cache)
        client.mutation(
            MutationOptions<Int, String, Unit>(
                mutationKey = queryKeyOf("mc", 4),
                onSuccess = { _, _, _ -> delay(10); states += 3; states += 4 },
                onSettled = { _, _, _, _ -> delay(10); states += 7; states += 8 },
            ) { delay(10); 5 },
        ).mutate("vars")
        advance(50)
        assertEquals(listOf(1, 2, 3, 4, 5, 6, 7, 8), states)
    }

    @Test
    fun TQ_mutationCache_5_cacheOnMutateRunsBeforeTheMutation() = runTest {
        val calls = mutableListOf<Call>()
        val cache = MutationCache(onMutate = { v, m -> calls += Call("onMutate", listOf(v), m, this) })
        val client = testClient(mutationCache = cache)
        val k = queryKeyOf("mc", 5)
        client.mutation(MutationOptions<Int, String, String>(mutationKey = k, onMutate = { "result" }) { delay(10); 5 }).mutate("vars")
        val mutation = client.mutationCache.getAll().single()
        assertEquals(listOf<Any?>("vars"), calls.single().args)
        assertSame(mutation, calls.single().mutation)
        assertEquals(k, calls.single().ctx.mutationKey)
        assertSame(client, calls.single().ctx.client)
    }

    @Test
    fun TQ_mutationCache_6_cacheOnMutateIsAwaited() = runTest {
        val states = mutableListOf<Int>()
        val client = testClient(mutationCache = MutationCache(onMutate = { _, _ -> delay(10); states += 1; states += 2 }))
        client.mutation(
            MutationOptions<Int, String, Unit>(mutationKey = queryKeyOf("mc", 6), onMutate = { delay(10); states += 3; states += 4 }) { delay(10); 5 },
        ).mutate("vars")
        advance(20)
        assertEquals(listOf(1, 2, 3, 4), states)
    }

    @Test
    fun TQ_mutationCache_8_findFiltersCorrectly() = runTest {
        val client = testClient()
        val k = queryKeyOf("mutation", "vars")
        client.mutation(MutationOptions<Unit, String, Unit>(mutationKey = k) { delay(10) }).mutate("vars")
        val mutation = client.mutationCache.getAll().single()
        assertSame(mutation, client.mutationCache.find(MutationFilters(mutationKey = k)))
        assertSame(mutation, client.mutationCache.find(MutationFilters(mutationKey = queryKeyOf("mutation"), exact = false)))
        assertNull(client.mutationCache.find(MutationFilters(mutationKey = queryKeyOf("unknown"))))
        assertSame(mutation, client.mutationCache.find(MutationFilters(predicate = { it.mutationKey?.parts?.first() == "mutation" })))
    }

    @Test
    fun TQ_mutationCache_9_findAllFiltersCorrectly() = runTest {
        val client = testClient()
        for ((k, v) in listOf(queryKeyOf("a", 1) to 1, queryKeyOf("a", 2) to 2, queryKeyOf("b") to 3)) {
            client.mutation(MutationOptions<Unit, Int, Unit>(mutationKey = k) { delay(10) }).mutate(v)
        }
        val (mutation1, mutation2) = client.mutationCache.getAll()
        assertEquals(2, client.mutationCache.findAll(MutationFilters(mutationKey = queryKeyOf("a"), exact = false)).size)
        assertSame(mutation1, client.mutationCache.find(MutationFilters(mutationKey = queryKeyOf("a", 1))))
        assertEquals(listOf(mutation2), client.mutationCache.findAll(MutationFilters(predicate = { it.mutationKey?.parts?.getOrNull(1) == 2L })))
        assertTrue(client.mutationCache.findAll(MutationFilters(mutationKey = queryKeyOf("unknown"))).isEmpty())
    }

    @Test
    fun TQ_mutationCache_10_unusedMutationIsRemovedAfterGcTime() = runTest {
        val client = testClient()
        var successes = 0
        client.mutation(
            MutationOptions<Unit, Int, Unit>(mutationKey = queryKeyOf("a", 1), gcTime = 10.milliseconds, onSuccess = { _, _, _ -> successes++ }) { delay(10) },
        ).mutate(1)
        advance(10)
        assertEquals(1, client.mutationCache.getAll().size)
        advance(10)
        assertTrue(client.mutationCache.getAll().isEmpty())
        assertEquals(1, successes)
    }

    @Test
    fun TQ_mutationCache_11_mutationIsKeptWhileAnObserverIsSubscribed() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<Int, Int, Unit>(gcTime = 10.milliseconds) { delay(10); it })
        observer.subscribe()
        assertTrue(client.mutationCache.getAll().isEmpty())
        observer.mutate(1)
        assertEquals(1, client.mutationCache.getAll().size)
        advance(10)
        assertEquals(1, client.mutationCache.getAll().size)
        observer.unsubscribe()
        assertEquals(1, client.mutationCache.getAll().size)
        advance(10)
        assertTrue(client.mutationCache.getAll().isEmpty())
    }

    @Test
    fun TQ_mutationCache_12_pendingMutationIsCollectedAfterItSettles() = runTest {
        val client = testClient()
        var successes = 0
        val observer = client.mutation(
            MutationOptions<String, Int, Unit>(gcTime = 10.milliseconds, onSuccess = { _, _, _ -> successes++ }) { delay(10); "data" },
        )
        observer.subscribe()
        observer.mutate(1)
        observer.unsubscribe()
        assertEquals(1, client.mutationCache.getAll().size)
        advance(10)
        assertEquals(1, client.mutationCache.getAll().size) // gcTime passed while pending: kept
        advance(10)
        assertTrue(client.mutationCache.getAll().isEmpty())
        assertEquals(1, successes)
    }

    @Test
    fun TQ_mutationCache_13_callbacksRunWithGcTimeZero() = runTest {
        val client = testClient()
        var successes = 0
        val observer = client.mutation(
            MutationOptions<String, Int, Unit>(gcTime = Duration.ZERO, onSuccess = { _, _, _ -> successes++ }) { delay(10); "data" },
        )
        observer.subscribe()
        observer.mutate(1)
        observer.unsubscribe()
        advance(10)
        assertTrue(client.mutationCache.getAll().isEmpty())
        assertEquals(1, successes)
    }

    @Test
    fun TQ_mutationCache_14_clearNotifiesAfterEveryMutationIsGone() = runTest {
        val client = testClient()
        val cache = client.mutationCache
        val m1 = cache.build(MutationOptions<Unit, Unit, Unit>())
        val m2 = cache.build(MutationOptions<Unit, Unit, Unit>())
        val calls = mutableListOf<Pair<MutationCacheEvent, List<Mutation<*, *, *>>>>()
        cache.subscribe { calls += it to cache.getAll() }
        cache.clear()
        assertEquals<List<Any?>>(listOf(MutationCacheEvent.Removed(m1) to emptyList(), MutationCacheEvent.Removed(m2) to emptyList<Mutation<*, *, *>>()), calls)
        assertTrue(cache.getAll().isEmpty())
    }

    @Test
    fun TQ_mutationCache_15_clearKeepsMutationsAddedByRemovalListeners() = runTest {
        val client = testClient()
        val cache = client.mutationCache
        val original = cache.build(MutationOptions<Unit, Unit, Unit>())
        val k = queryKeyOf("mc", 15)
        cache.subscribe { if (it is MutationCacheEvent.Removed && it.mutation === original) cache.build(MutationOptions<Unit, Unit, Unit>(mutationKey = k)) }
        cache.clear()
        assertEquals(listOf(k), cache.getAll().map { it.mutationKey })
    }

    @Test
    fun TQ_mutationCache_16_removeTakesOnlyTheTargetOutOfItsScope() = runTest {
        val client = testClient()
        val cache = client.mutationCache
        val m1 = cache.build(MutationOptions<String, Unit, Unit>(scope = "scope1") { "data1" })
        val m2 = cache.build(MutationOptions<String, Unit, Unit>(scope = "scope1") { "data2" })
        assertEquals(2, cache.getAll().size)
        cache.remove(m1)
        assertEquals(listOf<Mutation<*, *, *>>(m2), cache.getAll())
        // The scope still holds m2: it runs at once.
        assertEquals("data2", m2.execute(Unit))
    }

    @Test
    fun TQ_mutationCache_17_removingTheOnlyScopedMutationDropsTheScope() = runTest {
        val client = testClient()
        val cache = client.mutationCache
        val m = cache.build(MutationOptions<String, Unit, Unit>(scope = "scope1") { "data" })
        cache.remove(m)
        assertTrue(cache.getAll().isEmpty())
        assertEquals("next", cache.build(MutationOptions<String, Unit, Unit>(scope = "scope1") { "next" }).execute(Unit))
    }

    @Test
    fun TQ_mutationCache_18_removingAMissingMutationStillNotifies() = runTest {
        val client = testClient()
        val cache = client.mutationCache
        val m = cache.build(MutationOptions<String, Unit, Unit> { "data" })
        cache.remove(m)
        assertTrue(cache.getAll().isEmpty())
        val events = mutableListOf<MutationCacheEvent>()
        val handle = cache.subscribe { events += it }
        cache.remove(m)
        assertTrue(cache.getAll().isEmpty())
        assertEquals(listOf<MutationCacheEvent>(MutationCacheEvent.Removed(m)), events)
        handle.dispose()
    }
}

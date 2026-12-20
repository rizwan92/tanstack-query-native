package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.coroutines.cancellation.CancellationException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/** Ports of TanStack `cacheGc.test.tsx` (commit 40991b1). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqCacheGcTest {

    private fun TestScope.client() = testClient(defaults = DefaultOptions(queries = QueryDefaults(gcTime = 1000.milliseconds)))

    @Test
    fun TQ_cacheGc_4_onlyTheReplacementIsCollectedAfterARemovedFetchSettles() = runTest {
        val client = client()
        val key = queryKeyOf("replacement")
        val pending = async { runCatching { client.fetchQuery(QueryOptions<String>(key) { awaitCancellation() }) } }
        runCurrent()
        val removed = client.findQueries().single()
        client.clear()
        client.setQueryData<String>(key) { "replacement" }
        runCurrent()
        assertIs<CancellationException>(pending.await().exceptionOrNull())
        assertEquals("replacement", client.getQueryData<String>(key))
        assertFalse(removed.hasGcScheduled)
        advance(1000)
        assertTrue(client.findQueries().isEmpty())
    }

    /**
     * TanStack leaves the observer on the removed query, so it schedules nothing. Ours moves it to a fresh entry
     * (D03); the removed query still gets no timer, and the fresh one is collected after its gcTime.
     */
    @Test
    fun TQ_cacheGc_5_unsubscribeAfterClearSchedulesNoTimerForTheRemovedQuery() = runTest {
        val client = client()
        val key = queryKeyOf("observed")
        client.fetchQuery(QueryOptions(key) { "data" })
        val observer = QueryObserver(client, QueryOptions<String>(key, staleTime = StaleTime.Infinite))
        observer.subscribe()
        val removed = client.findQueries().single()
        assertFalse(removed.hasGcScheduled)
        client.clear()
        observer.unsubscribe()
        runCurrent()
        assertFalse(removed.hasGcScheduled)
        advance(1000)
        assertTrue(client.findQueries().isEmpty())
    }

    @Test
    fun TQ_cacheGc_6_unsubscribeDuringRemovalCancellationLeavesNoTimer() = runTest {
        val client = client()
        val key = queryKeyOf("aborted")
        var first = true
        lateinit var observer: QueryObserver<String, String>
        observer = QueryObserver(
            client,
            QueryOptions(key) {
                if (first) {
                    first = false
                    try {
                        awaitCancellation()
                    } finally {
                        observer.unsubscribe()
                    }
                }
                "fresh"
            },
        )
        observer.subscribe()
        runCurrent()
        val removed = observer.currentQuery
        assertFalse(removed.hasGcScheduled)
        client.clear()
        assertFalse(removed.hasGcScheduled)
        runCurrent()
        assertFalse(removed.hasGcScheduled)
        advance(1000)
        assertTrue(client.findQueries().isEmpty())
    }

    private fun TestScope.mutationClient() = testClient(
        defaults = DefaultOptions(
            queries = QueryDefaults(gcTime = 1000.milliseconds),
            mutations = MutationDefaults(gcTime = 1000.milliseconds),
        ),
    )

    @Test
    fun TQ_cacheGc_1_clearCancelsAMutationTimer() = runTest {
        val client = mutationClient()
        val mutation = client.mutationCache.build(MutationOptions<Unit, Unit, Unit>())
        assertTrue(mutation.hasGcScheduled)
        client.mutationCache.clear()
        assertTrue(client.mutationCache.getAll().isEmpty())
        assertFalse(mutation.hasGcScheduled)
    }

    @Test
    fun TQ_cacheGc_2_removeCancelsAMutationTimer() = runTest {
        val client = mutationClient()
        val mutation = client.mutationCache.build(MutationOptions<Unit, Unit, Unit>())
        assertTrue(mutation.hasGcScheduled)
        client.mutationCache.remove(mutation)
        assertTrue(client.mutationCache.getAll().isEmpty())
        assertFalse(mutation.hasGcScheduled)
    }

    @Test
    fun TQ_cacheGc_3_resetAfterClearSchedulesNoMutationTimer() = runTest {
        val client = mutationClient()
        val observer = client.mutation(MutationOptions<String, Unit, Unit> { delay(1); "done" })
        observer.subscribe() // TanStack attaches on mutate; here the observer attaches while subscribed (W3-06)
        observer.mutateAsync(Unit)
        val mutation = observer.currentMutation!!
        assertFalse(mutation.hasGcScheduled)
        client.clear()
        observer.reset()
        assertFalse(mutation.hasGcScheduled)
    }
}

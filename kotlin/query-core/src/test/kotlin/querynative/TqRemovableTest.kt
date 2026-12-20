package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes

/** Ports of TanStack `removable.test.tsx` (commit 40991b1), checked through a query's garbage collection. */
@OptIn(ExperimentalCoroutinesApi::class)
class TqRemovableTest {

    private val key = queryKeyOf("removable")

    @Test
    fun TQ_removable_1_defaultGcTimeIsFiveMinutes() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key) { "data" })
        assertEquals(5.minutes, client.findQueries().single().currentGcTime)
        advance(5 * 60 * 1000 - 1)
        assertNotNull(client.queryState(key))
        advance(1)
        assertNull(client.queryState(key))
    }

    @Test
    fun TQ_removable_3_explicitSmallerGcTimeIsUsed() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key, gcTime = 1000.milliseconds) { "data" })
        assertEquals(1000.milliseconds, client.findQueries().single().currentGcTime)
        advance(1000)
        assertNull(client.queryState(key))
    }

    @Test
    fun TQ_removable_7_infiniteGcTimeNeverSchedules() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key, gcTime = Duration.INFINITE) { "data" })
        assertFalse(client.findQueries().single().hasGcScheduled)
        advance(24 * 60 * 60 * 1000L)
        assertEquals("data", client.queryData(key))
    }

    @Test
    fun TQ_removable_8_reschedulingReplacesThePreviousTimer() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions(key, gcTime = 1000.milliseconds) { "data" })
        observer.subscribe()
        observer.unsubscribe()
        advance(500)
        observer.subscribe()
        observer.unsubscribe()
        advance(500)
        assertNotNull(client.queryState(key)) // the first timer was cleared
        advance(500)
        assertNull(client.queryState(key))
    }

    @Test
    fun TQ_removable_12_removalClearsTheScheduledTimer() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key, gcTime = 1000.milliseconds) { "data" })
        val query = client.findQueries().single()
        assertTrue(query.hasGcScheduled)
        client.removeQueries()
        assertFalse(query.hasGcScheduled)
    }
}

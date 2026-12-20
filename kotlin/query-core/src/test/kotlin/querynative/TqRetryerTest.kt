package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds

/** Ports of TanStack `retryer.test.tsx` (commit 40991b1), through queries (the retryer is internal). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqRetryerTest {

    private val key = queryKeyOf("retryer")

    @Test
    fun TQ_retryer_4_synchronousThrowIsRetried() = runTest {
        val client = testClient()
        var calls = 0
        val promise = async {
            client.fetchQuery(QueryOptions(key, retry = RetryPolicy.times(1)) {
                calls++
                if (calls == 1) throw Boom("sync throw")
                "success"
            })
        }
        advance(5000)
        assertEquals("success", promise.await())
        assertEquals(2, calls)
    }

    /** `retry: true` is [RetryPolicy.Always] (W2-09). */
    @Test
    fun TQ_retryer_5_defaultBackoffIsExponentialCappedAt30Seconds() = runTest {
        val client = testClient()
        val times = mutableListOf<Long>()
        val promise = async {
            client.fetchQuery(QueryOptions(key, retry = RetryPolicy.Always) {
                times += client.clock.now()
                if (times.size < 7) throw Boom("failed")
                "success"
            })
        }
        advance(100_000)
        assertEquals("success", promise.await())
        assertEquals(listOf(1000L, 2000L, 4000L, 8000L, 16000L, 30000L), times.zipWithNext { a, b -> b - a })
    }

    @Test
    fun TQ_retryer_7_cancelAfterSuccessIsIgnored() = runTest {
        val client = testClient()
        assertEquals("success", client.fetchQuery(QueryOptions(key) { "success" }))
        client.cancelQueries(key)
        runCurrent()
        assertEquals("success", client.queryData(key))
        assertEquals(QueryStatus.Success, client.queryState(key)!!.status)
    }

    @Test
    fun TQ_retryer_8_leavingRejectsThePendingRetryWithTheError() = runTest {
        val client = testClient()
        val error = Boom("failed")
        var calls = 0
        val observer = QueryObserver(client, QueryOptions<String>(key, retry = RetryPolicy.times(1)) { calls++; throw error })
        observer.subscribe()
        runCurrent()
        assertEquals(1, calls)
        observer.unsubscribe()
        advance(5000)
        assertEquals(1, calls)
        assertSame(error, client.queryState(key)!!.error)
        assertEquals(QueryStatus.Error, client.queryState(key)!!.status)
    }

    @Test
    fun TQ_retryer_9_rejoiningResumesTheStoppedRetry() = runTest {
        val client = testClient()
        var calls = 0
        val observer = QueryObserver(client, QueryOptions(key, retry = RetryPolicy.times(1)) {
            calls++
            if (calls == 1) throw Boom("failed")
            "success"
        })
        observer.subscribe()
        runCurrent()
        observer.unsubscribe()
        observer.subscribe()
        advance(5000)
        assertEquals("success", client.queryData(key))
        assertEquals(2, calls)
    }

    // ---- Wave 2 ----

    private fun TestScope.cancelledRetryNeverPauses(setUnavailable: (QueryClient) -> Unit) {
        val client = testClient(focus = FocusManager(), online = OnlineManager())
        var calls = 0
        launch {
            runCatching {
                client.fetchQuery(QueryOptions<String>(key, retry = RetryPolicy.times(1), retryDelay = RetryDelay.fixed(100.milliseconds)) {
                    calls++
                    throw Boom("synthetic failure")
                })
            }
        }
        runCurrent()
        client.cancelQueries(key)
        setUnavailable(client)
        advance(100)
        assertEquals(FetchStatus.Idle, client.queryState(key)!!.fetchStatus) // never paused
        assertEquals(1, calls)
    }

    @Test
    fun TQ_retryer_1_cancelledRetryDoesNotPauseOfflineOrUnfocused() = runTest {
        cancelledRetryNeverPauses { it.onlineManager.setOnline(false) }
        cancelledRetryNeverPauses { it.focusManager.setFocused(false) }
    }

    @Test
    fun TQ_retryer_12_offlineFirstStartsOfflineButPausesTheRetry() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        online.setOnline(false)
        var calls = 0
        launch {
            client.fetchQuery(QueryOptions(key, networkMode = NetworkMode.OfflineFirst, retry = RetryPolicy.times(1)) {
                calls++
                if (calls == 1) throw Boom("failed") else "success"
            })
        }
        advance(5000)
        assertEquals(1, calls)
        assertEquals(FetchStatus.Paused, client.queryState(key)!!.fetchStatus)
        assertEquals(QueryStatus.Pending, client.queryState(key)!!.status)
        online.setOnline(true) // let the paused fetch finish
        runCurrent()
        assertEquals(2, calls)
    }

    @Test
    fun TQ_retryer_13_networkModeDecidesWhetherAFetchCanStartOffline() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        online.setOnline(false)
        val onlineMode = QueryObserver(client, QueryOptions(queryKeyOf("online")) { "" })
        val offlineFirst = QueryObserver(client, QueryOptions(queryKeyOf("offlineFirst"), networkMode = NetworkMode.OfflineFirst) { "" })
        onlineMode.subscribe()
        offlineFirst.subscribe()
        assertEquals(FetchStatus.Paused, onlineMode.result.value.fetchStatus)
        assertEquals(FetchStatus.Fetching, offlineFirst.result.value.fetchStatus)
        online.setOnline(true)
        runCurrent()
        assertTrue(onlineMode.result.value.isSuccess)
    }
}

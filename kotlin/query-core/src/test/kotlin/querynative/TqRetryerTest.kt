package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertSame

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

    /** `retry: true` is Wave 2; an always-true predicate gives the same unlimited retries. */
    @Test
    fun TQ_retryer_5_defaultBackoffIsExponentialCappedAt30Seconds() = runTest {
        val client = testClient()
        val times = mutableListOf<Long>()
        val promise = async {
            client.fetchQuery(QueryOptions(key, retry = { _, _ -> true }) {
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
}

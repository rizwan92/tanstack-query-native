package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds

/** SPEC §14 Wave 4: many queries (W4-01…W4-04). */
@OptIn(ExperimentalCoroutinesApi::class)
class Wave4Test {

    private fun key(n: Int) = queryKeyOf("w4", n)

    private fun query(n: Int, latency: Long = 10) = QueryOptions(key(n)) { delay(latency); "d$n" }

    @Test
    fun W4_01_resultsInOrderAndSetQueriesAddsRemovesAndReorders() = runTest {
        val client = testClient()
        val observer = QueriesObserver(client, listOf(query(1), query(2)))
        val handle = observer.subscribe { }
        advance(10)
        assertEquals(listOf<Any?>("d1", "d2"), observer.getCurrentResult().map { it.data })
        val (o1, o2) = observer.getObservers()

        observer.setQueries(listOf(query(2), query(3), query(1)))
        assertSame(o2, observer.getObservers()[0])
        assertSame(o1, observer.getObservers()[2])
        advance(10)
        assertEquals(listOf<Any?>("d2", "d3", "d1"), observer.getCurrentResult().map { it.data })

        observer.setQueries(listOf(query(3)))
        assertEquals(0, client.queryCache.find(QueryFilters(queryKey = key(1)))?.observerCount)
        assertEquals(0, client.queryCache.find(QueryFilters(queryKey = key(2)))?.observerCount)
        assertEquals(listOf<Any?>("d3"), observer.getCurrentResult().map { it.data })

        // Equal keys in one list share one query.
        var calls = 0
        val shared = QueryOptions(key(9)) { calls++; delay(10); "s" }
        observer.setQueries(listOf(shared, shared))
        advance(10)
        assertEquals(1, calls)
        assertSame(observer.getQueries()[0], observer.getQueries()[1])
        assertEquals(2, observer.getQueries()[0].observerCount)

        handle.dispose()
        assertTrue(observer.getQueries().all { it.observerCount == 0 })
    }

    @Test
    fun W4_02_combineIsMemoised() = runTest {
        val client = testClient()
        var runs = 0
        val combine: (List<QueryResult<Any?>>) -> List<Any?> = { results -> runs++; results.map { it.data } }
        val observer = QueriesObserver(client, listOf(query(1), query(2)), combine)
        val handle = observer.subscribe { }
        advance(10)
        val combined = observer.getCombinedResult()
        assertEquals(listOf<Any?>("d1", "d2"), combined)
        val runsAfterLoad = runs

        // Same results and same function: the same value, no new run.
        observer.setQueries(listOf(query(1), query(2)), combine)
        assertSame(combined, observer.getCombinedResult())
        assertEquals(runsAfterLoad, runs)

        // A new function runs again; an equal value keeps its instance.
        val other: (List<QueryResult<Any?>>) -> List<Any?> = { results -> runs++; results.map { it.data } }
        observer.setQueries(listOf(query(1), query(2)), other)
        assertEquals(runsAfterLoad + 1, runs)
        assertSame(combined, observer.getCombinedResult())

        // A changed result runs again with a new value.
        client.setQueryData<String>(key(2)) { "x" }
        assertEquals(listOf<Any?>("d1", "x"), observer.getCombinedResult())
        assertEquals(runsAfterLoad + 2, runs)
        handle.dispose()
    }

    @Test
    fun W4_03_watchQueriesEmitsTheCombinedValue() = runTest {
        val client = testClient()
        val emitted = record(client.watchQueries(listOf(query(1), query(2, latency = 20))) { results -> results.count { it.isSuccess } })
        runCurrent()
        assertEquals(1, client.queryCache.find(QueryFilters(queryKey = key(1)))?.observerCount)
        advance(20)
        assertEquals(listOf(0, 1, 2), emitted)

        val lists = record(client.watchQueries(listOf(query(1), query(2))))
        runCurrent()
        assertEquals(listOf<Any?>("d1", "d2"), lists.last().map { it.data })
    }

    @Test
    fun W4_04_eachEntryKeepsTheSingleQueryRules() = runTest {
        val client = testClient()
        client.setQueryData<String>(key(1)) { "fresh" }
        var fetches1 = 0
        val fresh = QueryOptions(key(1), staleTime = StaleTime(1000.milliseconds)) { fetches1++; "new" }
        val placeholder = QueryOptions<String>(key(2), placeholderData = { _, _ -> "ph" }) { delay(10); "real" }
        val selected = QueryOptions(key(3)) { delay(10); 21 }.withSelect { it * 2 }
        val quiet = QueryOptions(key(4), notifyOnChangeProps = NotifyOnChangeProps(QueryResultProperty.Data)) { delay(10); "q" }
        val observer = QueriesObserver(client, listOf(fresh, placeholder, selected, quiet))
        val calls = mutableListOf<List<QueryResult<Any?>>>()
        val handle = observer.subscribe { calls += it }
        runCurrent()

        val now = observer.getCurrentResult()
        assertEquals(0, fetches1) // mount rule: fresh data is not refetched
        assertEquals("ph", now[1].data)
        assertTrue(now[1].isPlaceholderData)
        assertEquals(QueryStatus.Pending, now[3].status) // notifyOnChangeProps: the fetching change was not delivered
        assertEquals(FetchStatus.Idle, now[3].fetchStatus)

        advance(10)
        val done = observer.getCurrentResult()
        assertEquals("real", done[1].data)
        assertFalse(done[1].isPlaceholderData)
        assertEquals(42, done[2].data)
        assertEquals("q", done[3].data)
        assertTrue(calls.isNotEmpty())
        handle.dispose()
    }
}

package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import java.math.BigInteger
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/** Ports of TanStack `queriesObserver.test.tsx` (commit 40991b1). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqQueriesObserverTest {

    private val key1 = queryKeyOf("queries", 1)
    private val key2 = queryKeyOf("queries", 2)
    private val key3 = queryKeyOf("queries", 3)

    /** A counting query function that returns [value] at once (TanStack `vi.fn().mockReturnValue`). */
    private class Fn<T : Any>(private val value: T) {
        var calls = 0
        val fn: suspend (QueryFunctionContext) -> T = { calls++; value }
    }

    /** One entry as `status/fetchStatus/data`, for compact sequence checks. */
    private fun QueryResult<Any?>.line() = "${status.name.lowercase()}/${fetchStatus.name.lowercase()}/$data"

    private fun List<QueryResult<Any?>>.lines() = map { it.line() }

    private fun <R> QueriesObserver<R>.record(): Pair<MutableList<List<QueryResult<Any?>>>, kotlinx.coroutines.DisposableHandle> {
        val calls = mutableListOf<List<QueryResult<Any?>>>()
        val handle = subscribe { calls += it }
        return calls to handle
    }

    @Test
    fun TQ_queriesObserver_1_optimisticReadForAnotherListKeepsTheCurrentSnapshot() = runTest {
        val client = testClient()
        val first = QueryOptions<Int>(key1, enabled = false, placeholderData = { _, _ -> 1 })
        val second = QueryOptions<Int>(key2, enabled = false, placeholderData = { _, _ -> 2 })
        val third = QueryOptions<Int>(key3, enabled = false, placeholderData = { _, _ -> 3 })
        val observer = QueriesObserver(client, listOf(first, second))
        val current = observer.getCurrentResult()

        val optimistic = observer.getOptimisticResult(listOf(first.copy(placeholderData = { _, _ -> 4 }), third))

        assertEquals(listOf<Any?>(4, 3), optimistic.results.map { it.data })
        assertSame(current, observer.getCurrentResult())
    }

    @Test
    fun TQ_queriesObserver_2_resultHasEveryQuery() = runTest {
        val client = testClient()
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = Fn(1).fn), QueryOptions(key2, queryFn = Fn(2).fn)))
        val (calls, handle) = observer.record()
        runCurrent()
        handle.dispose()
        assertEquals(listOf<Any?>(1, 2), calls.last().map { it.data })
    }

    @Test
    fun TQ_queriesObserver_3_getQueriesReturnsTheCurrentQueries() = runTest {
        val client = testClient()
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = Fn(1).fn), QueryOptions(key2, queryFn = Fn(2).fn)))
        val handle = observer.subscribe { }
        runCurrent()
        val queries = observer.getQueries()
        assertEquals(2, queries.size)
        assertEquals(key1, queries[0].queryKey)
        assertEquals(key2, queries[1].queryKey)
        handle.dispose()
    }

    @Test
    fun TQ_queriesObserver_4_updatesWhenAQueryUpdates() = runTest {
        val client = testClient()
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = Fn(1).fn), QueryOptions(key2, queryFn = Fn(2).fn)))
        val results = mutableListOf(observer.getCurrentResult())
        val handle = observer.subscribe { results += it }
        runCurrent()
        client.setQueryData<Int>(key2) { 3 }
        handle.dispose()

        assertEquals(
            listOf(
                listOf("pending/idle/null", "pending/idle/null"),
                listOf("pending/fetching/null", "pending/idle/null"),
                listOf("pending/fetching/null", "pending/fetching/null"),
                listOf("success/idle/1", "pending/fetching/null"),
                listOf("success/idle/1", "success/idle/2"),
                listOf("success/idle/1", "success/idle/3"),
            ),
            results.map { it.lines() },
        )
    }

    @Test
    fun TQ_queriesObserver_5_getObserversReturnsTheChildObservers() = runTest {
        val client = testClient()
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = Fn(1).fn), QueryOptions(key2, queryFn = Fn(2).fn)))
        val handle = observer.subscribe { }
        runCurrent()
        val observers = observer.getObservers()
        assertEquals(2, observers.size)
        assertEquals(key1, observers[0].currentQuery.queryKey)
        assertEquals(key2, observers[1].currentQuery.queryKey)
        handle.dispose()
    }

    @Test
    fun TQ_queriesObserver_6_updatesWhenAQueryIsRemoved() = runTest {
        val client = testClient()
        val fn1 = Fn(1)
        val fn2 = Fn(2)
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = fn1.fn), QueryOptions(key2, queryFn = fn2.fn)))
        val results = mutableListOf(observer.getCurrentResult())
        val handle = observer.subscribe { results += it }
        runCurrent()
        observer.setQueries(listOf(QueryOptions(key2, queryFn = fn2.fn)))

        val active = { key: QueryKey -> client.queryCache.find(QueryFilters(queryKey = key, type = QueryTypeFilter.Active)) }
        assertNull(active(key1))
        assertEquals(key2, active(key2)?.queryKey)
        handle.dispose()
        assertNull(active(key1))
        assertNull(active(key2))

        assertEquals(6, results.size)
        assertEquals(listOf("success/idle/1", "success/idle/2"), results[4].lines())
        assertEquals(listOf("success/idle/2"), results[5].lines())
    }

    @Test
    fun TQ_queriesObserver_7_updatesWhenAQueryChangedPosition() = runTest {
        val client = testClient()
        val fn1 = Fn(1)
        val fn2 = Fn(2)
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = fn1.fn), QueryOptions(key2, queryFn = fn2.fn)))
        val results = mutableListOf(observer.getCurrentResult())
        val handle = observer.subscribe { results += it }
        runCurrent()
        val before = observer.getObservers()
        observer.setQueries(listOf(QueryOptions(key2, queryFn = fn2.fn), QueryOptions(key1, queryFn = fn1.fn)))
        handle.dispose()

        assertEquals(6, results.size)
        assertEquals(listOf("success/idle/2", "success/idle/1"), results[5].lines())
        assertEquals(before.reversed(), observer.getObservers()) // a moved entry keeps its observer
    }

    @Test
    fun TQ_queriesObserver_8_noUpdateWhenNothingChanged() = runTest {
        val client = testClient()
        val fn1 = Fn(1)
        val fn2 = Fn(2)
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = fn1.fn), QueryOptions(key2, queryFn = fn2.fn)))
        val results = mutableListOf(observer.getCurrentResult())
        val handle = observer.subscribe { results += it }
        runCurrent()
        observer.setQueries(listOf(QueryOptions(key1, queryFn = fn1.fn), QueryOptions(key2, queryFn = fn2.fn)))
        runCurrent()
        handle.dispose()

        assertEquals(5, results.size)
        assertEquals(listOf("success/idle/1", "success/idle/2"), results[4].lines())
    }

    @Test
    fun TQ_queriesObserver_9_subscribeTriggersEveryFetch() = runTest {
        val client = testClient()
        val fn1 = Fn(1)
        val fn2 = Fn(2)
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = fn1.fn), QueryOptions(key2, queryFn = fn2.fn)))
        val handle = observer.subscribe { }
        runCurrent()
        handle.dispose()
        assertEquals(1, fn1.calls)
        assertEquals(1, fn2.calls)
    }

    @Test
    fun TQ_queriesObserver_10_observerStaysWhileASubscriptionRemains() = runTest {
        val client = testClient()
        val observer = QueriesObserver(client, listOf(QueryOptions(key1) { delay(20); 1 }))
        var calls1 = 0
        var calls2 = 0
        val handle1 = observer.subscribe { calls1++ }
        val handle2 = observer.subscribe { calls2++ }
        handle1.dispose()
        advance(20)

        assertEquals(1, calls1) // pending (fetching)
        assertEquals(1, calls2) // success
        assertEquals(1, client.queryCache.find(QueryFilters(queryKey = key1))?.observerCount)
        handle2.dispose()
    }

    @Test
    fun TQ_queriesObserver_11_duplicateKeysInDifferentPositions() = runTest {
        val client = testClient()
        val fn1 = Fn(1)
        val fn2 = Fn(2)
        val list = listOf(QueryOptions(key1, queryFn = fn1.fn), QueryOptions(key2, queryFn = fn2.fn), QueryOptions(key1, queryFn = fn1.fn))
        val observer = QueriesObserver(client, list)
        val results = mutableListOf<List<QueryResult<Any?>>>()
        val handle = observer.subscribe { results += it }
        runCurrent()
        handle.dispose()

        // Each position has its own observer; both key1 positions share one query and one fetch. Unlike TanStack, the
        // second key1 position shows `fetching` as soon as it joins the running fetch (one extra frame).
        assertEquals(
            listOf(
                listOf("pending/fetching/null", "pending/idle/null", "pending/idle/null"),
                listOf("pending/fetching/null", "pending/fetching/null", "pending/idle/null"),
                listOf("pending/fetching/null", "pending/fetching/null", "pending/fetching/null"),
                listOf("success/idle/1", "pending/fetching/null", "pending/fetching/null"),
                listOf("success/idle/1", "pending/fetching/null", "success/idle/1"),
                listOf("success/idle/1", "success/idle/2", "success/idle/1"),
            ),
            results.map { it.lines() },
        )
        assertEquals(1, fn1.calls)
        assertEquals(1, fn2.calls)
        assertSame(observer.getQueries()[0], observer.getQueries()[2])
    }

    @Test
    fun TQ_queriesObserver_12_notifiesWhenResultsChangeWithoutStructuralChange() = runTest {
        val client = testClient()
        val fn1 = Fn(1)
        val fn2 = Fn(2)
        client.setQueryData<Int>(key1) { 1 }
        client.setQueryData<Int>(key2) { 2 }
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = fn1.fn), QueryOptions(key2, queryFn = fn2.fn)))
        val results = mutableListOf(observer.getCurrentResult())
        val handle = observer.subscribe { results += it }
        val baseline = results.size

        observer.setQueries(
            listOf(
                QueryOptions(key1, queryFn = fn1.fn).withSelect { it + 100 },
                QueryOptions(key2, queryFn = fn2.fn).withSelect { it + 100 },
            ),
        )
        runCurrent()
        handle.dispose()

        assertTrue(results.size > baseline)
        assertEquals(listOf<Any?>(101, 102), results.last().map { it.data })
        assertTrue(results.last().all { it.isSuccess })
    }

    private data class Counted(val count: Int, val results: List<QueryResult<Any?>>)

    @Test
    fun TQ_queriesObserver_13_addedQueriesRecomputeTheCombinedResult() = runTest {
        val client = testClient()
        val combine: (List<QueryResult<Any?>>) -> Counted = { Counted(it.size, it) }
        val fn1 = Fn(1)
        val fn2 = Fn(2)
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = fn1.fn)), combine)

        val initial = observer.getOptimisticResult(listOf(QueryOptions(key1, queryFn = fn1.fn)), combine)
        assertEquals(1, initial.combined(initial.results).count)

        val added = observer.getOptimisticResult(listOf(QueryOptions(key1, queryFn = fn1.fn), QueryOptions(key2, queryFn = fn2.fn)), combine)
        assertEquals(2, added.combined(added.results).count)
    }

    private fun failingQuery(throwOnError: Boolean? = null, throwOnErrorFn: ((Throwable, Query<String>) -> Boolean)? = null) =
        QueryOptions<String>(key1, retry = RetryPolicy.Never, throwOnError = throwOnError, throwOnErrorFn = throwOnErrorFn) {
            delay(10)
            throw Boom("error")
        }

    private val dataOf: (List<QueryResult<Any?>>) -> List<Any?> = { results -> results.map { it.data } }

    @Test
    fun TQ_queriesObserver_16_throwOnErrorFailureNotifiesWithAnUnchangedCombinedResult() = runTest {
        val client = testClient()
        val query = failingQuery(throwOnError = true)
        val observer = QueriesObserver(client, listOf(query), dataOf)
        observer.setQueries(listOf(query), dataOf)
        val optimistic = observer.getOptimisticResult(listOf(query), dataOf)
        assertEquals(listOf<Any?>(null), optimistic.combined())

        val (results, handle) = observer.record()
        advance(10)
        assertEquals(1, results.size)
        assertEquals(QueryStatus.Error, results[0][0].status)
        assertEquals("error", results[0][0].error?.message)
        handle.dispose()
    }

    @Test
    fun TQ_queriesObserver_17_failureWithoutThrowOnErrorDoesNotNotify() = runTest {
        val client = testClient()
        val query = failingQuery()
        val observer = QueriesObserver(client, listOf(query), dataOf)
        observer.setQueries(listOf(query), dataOf)
        assertEquals(listOf<Any?>(null), observer.getOptimisticResult(listOf(query), dataOf).combined())

        val (results, handle) = observer.record()
        advance(10)
        assertEquals(0, results.size)
        assertEquals(QueryStatus.Error, observer.getCurrentResult()[0].status)
        handle.dispose()
    }

    @Test
    fun TQ_queriesObserver_18_throwOnErrorFnReturningTrueNotifies() = runTest {
        val client = testClient()
        val seen = mutableListOf<Pair<Throwable, Query<String>>>()
        val query = failingQuery(throwOnErrorFn = { error, q -> seen += error to q; true })
        val observer = QueriesObserver(client, listOf(query), dataOf)
        observer.setQueries(listOf(query), dataOf)
        assertEquals(listOf<Any?>(null), observer.getOptimisticResult(listOf(query), dataOf).combined())

        val (results, handle) = observer.record()
        advance(10)
        assertEquals(1, results.size)
        assertEquals("error", seen.last().first.message)
        assertSame(client.queryCache.find(QueryFilters(queryKey = key1)), seen.last().second)
        handle.dispose()
    }

    @Test
    fun TQ_queriesObserver_19_throwOnErrorFnReturningFalseDoesNotNotify() = runTest {
        val client = testClient()
        val seen = mutableListOf<Pair<Throwable, Query<String>>>()
        val query = failingQuery(throwOnErrorFn = { error, q -> seen += error to q; false })
        val observer = QueriesObserver(client, listOf(query), dataOf)
        observer.setQueries(listOf(query), dataOf)
        assertEquals(listOf<Any?>(null), observer.getOptimisticResult(listOf(query), dataOf).combined())

        val (results, handle) = observer.record()
        advance(10)
        assertEquals(0, results.size)
        assertEquals("error", seen.last().first.message)
        assertSame(client.queryCache.find(QueryFilters(queryKey = key1)), seen.last().second)
        handle.dispose()
    }

    @Test
    fun TQ_queriesObserver_20_noNotificationWhileAFailedThrowOnErrorQueryRefetches() = runTest {
        val client = testClient()
        var count = 0
        val query = QueryOptions<String>(key1, retry = RetryPolicy.Never, throwOnError = true, notifyOnChangeProps = NotifyOnChangeProps.All) {
            delay(10)
            if (count++ == 0) "data" else throw Boom("error")
        }
        val observer = QueriesObserver(client, listOf(query), dataOf)
        observer.setQueries(listOf(query), dataOf)
        assertEquals(listOf<Any?>(null), observer.getOptimisticResult(listOf(query), dataOf).combined())

        val (results, handle) = observer.record()
        advance(10)
        assertEquals(1, results.size)
        assertEquals("success/idle/data", results.last()[0].line())

        launch { client.refetchQueries(QueryFilters(queryKey = key1)) }
        advance(10)
        assertEquals(2, results.size)
        assertEquals("error/idle/data", results.last()[0].line())

        launch { client.refetchQueries(QueryFilters(queryKey = key1)) }
        runCurrent()
        with(observer.getCurrentResult()[0]) {
            assertEquals(QueryStatus.Error, status)
            assertEquals(FetchStatus.Fetching, fetchStatus)
        }
        assertEquals(2, results.size)

        advance(10)
        assertEquals(3, results.size)
        with(results.last()[0]) {
            assertEquals(QueryStatus.Error, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
        }
        handle.dispose()
    }

    @Test
    fun TQ_queriesObserver_21_removedQueriesRecomputeTheCombinedResult() = runTest {
        val client = testClient()
        val combine: (List<QueryResult<Any?>>) -> Counted = { Counted(it.size, it) }
        val fn1 = Fn(1)
        val fn2 = Fn(2)
        val both = listOf(QueryOptions(key1, queryFn = fn1.fn), QueryOptions(key2, queryFn = fn2.fn))
        val observer = QueriesObserver(client, both, combine)

        val initial = observer.getOptimisticResult(both, combine)
        assertEquals(2, initial.combined(initial.results).count)

        val removed = observer.getOptimisticResult(listOf(QueryOptions(key1, queryFn = fn1.fn)), combine)
        assertEquals(1, removed.combined(removed.results).count)
    }

    @Test
    fun TQ_queriesObserver_22_noStaleCombinedResultWhenAQueryUpdatesBeforeSetQueries() = runTest {
        val client = testClient()
        val combine: (List<QueryResult<Any?>>) -> Counted = { Counted(it.size, it) }
        val fn1: suspend (QueryFunctionContext) -> Int = { delay(10); 1 }
        val fn2: suspend (QueryFunctionContext) -> Int = { delay(10); 2 }
        val queries1 = listOf(QueryOptions(key1, queryFn = fn1))
        val queries2 = listOf(QueryOptions(key1, queryFn = fn1), QueryOptions(key2, queryFn = fn2))

        val observer = QueriesObserver(client, queries1, combine)
        val handle = observer.subscribe { }
        observer.setQueries(queries1, combine)

        val first = observer.getOptimisticResult(queries2, combine)
        assertEquals(2, first.combined(first.results).count)

        advance(10) // the observed query resolves before setQueries runs

        val second = observer.getOptimisticResult(queries2, combine)
        assertEquals(2, second.combined(second.results).count)
        handle.dispose()
    }

    @Test
    fun TQ_queriesObserver_23_replacedQueriesOfTheSameLengthRecomputeTheCombinedResult() = runTest {
        val client = testClient()
        val combine: (List<QueryResult<Any?>>) -> List<QueryStatus> = { results -> results.map { it.status } }
        client.setQueryData<String>(key1) { "cached-1" }
        val fn1 = Fn("1")
        val fn2 = Fn("2")
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = fn1.fn)), combine)

        val initial = observer.getOptimisticResult(listOf(QueryOptions(key1, queryFn = fn1.fn)), combine)
        assertEquals(listOf(QueryStatus.Success), initial.combined(initial.results))

        val replaced = observer.getOptimisticResult(listOf(QueryOptions(key2, queryFn = fn2.fn)), combine)
        assertEquals(listOf(QueryStatus.Pending), replaced.combined(replaced.results))
    }

    @Test
    fun TQ_queriesObserver_24_newCombineFunctionRecomputes() = runTest {
        val client = testClient()
        val combine1: (List<QueryResult<Any?>>) -> Int = { it.size }
        val combine2: (List<QueryResult<Any?>>) -> Int = { it.size * 4 }
        val queries = listOf(QueryOptions(key1, queryFn = Fn(1).fn), QueryOptions(key2, queryFn = Fn(2).fn))
        val observer = QueriesObserver(client, queries, combine1)

        val first = observer.getOptimisticResult(queries, combine1)
        val second = observer.getOptimisticResult(queries, combine2)
        assertEquals(2, first.combined(first.results))
        assertEquals(8, second.combined(second.results))
    }

    @Test
    fun TQ_queriesObserver_25_combinedWithoutArgumentUsesTheOptimisticResults() = runTest {
        val client = testClient()
        val combine: (List<QueryResult<Any?>>) -> Int = { it.size }
        val query = QueryOptions(key1, queryFn = Fn(1).fn)
        val observer = QueriesObserver(client, listOf(query), combine)
        assertEquals(1, observer.getOptimisticResult(listOf(query), combine).combined())
    }

    @Test
    fun TQ_queriesObserver_27_combinedResultIsCachedWhenNothingChanged() = runTest {
        val client = testClient()
        var calls = 0
        val combine: (List<QueryResult<Any?>>) -> Counted = { calls++; Counted(it.size, it) }
        val queries = listOf(QueryOptions(key1, queryFn = Fn(1).fn))
        val observer = QueriesObserver(client, queries, combine)

        val first = observer.getOptimisticResult(queries, combine)
        val second = observer.getOptimisticResult(queries, combine)
        assertSame(first.combined(first.results), second.combined(second.results))
        assertEquals(2, calls) // once at construction, once for the first optimistic read (it shows the fetch), none after
    }

    @Test
    fun TQ_queriesObserver_28_falsyCombinedResultsAreCached() = runTest {
        val client = testClient()
        val values: List<Any?> = listOf(0, -0.0, Double.NaN, false, "", null, BigInteger.ZERO)
        values.forEachIndexed { i, value ->
            var calls = 0
            val combine: (List<QueryResult<Any?>>) -> Any? = { calls++; value }
            val queries = listOf(QueryOptions(queryKeyOf("falsy", i)) { 1 })
            val observer = QueriesObserver(client, queries, combine)
            calls = 0 // count only the optimistic reads
            val first = observer.getOptimisticResult(queries, combine)
            first.combined(first.results)
            val second = observer.getOptimisticResult(queries, combine)
            second.combined(second.results)
            assertEquals(1, calls, "value $value: the second read reuses the first")
        }
    }

    @Test
    fun TQ_queriesObserver_30_queryAddedWhileSubscribedIsSubscribed() = runTest {
        val client = testClient()
        val fn1 = Fn(1)
        val fn2 = Fn(2)
        val observer = QueriesObserver(client, listOf(QueryOptions(key1, queryFn = fn1.fn), QueryOptions(key2, queryFn = fn2.fn)))
        val (results, handle) = observer.record()
        runCurrent()
        assertEquals(listOf("success/idle/1", "success/idle/2"), results.last().lines())

        observer.setQueries(
            listOf(QueryOptions(key1, queryFn = fn1.fn), QueryOptions(key2, queryFn = fn2.fn), QueryOptions(key3) { delay(10); 3 }),
        )
        advance(10)
        handle.dispose()
        assertEquals(listOf("success/idle/1", "success/idle/2", "success/idle/3"), results.last().lines())
    }

    @Test
    fun TQ_queriesObserver_31_movedOffQueryIsNotKeptByTheObserver() = runTest {
        val client = testClient()
        val oldKey = queryKeyOf("queries", "old")
        val observer = QueriesObserver(client, listOf(QueryOptions(oldKey) { 1 }))
        val handle = observer.subscribe { }
        runCurrent()
        val oldQuery = client.queryCache.find(QueryFilters(queryKey = oldKey))!!

        observer.setQueries(listOf(QueryOptions(queryKeyOf("queries", "new")) { 2 }))
        client.removeQueries(QueryFilters(queryKey = oldKey))
        runCurrent()

        // Native analog of the WeakRef check: nothing in the observer still points at the old query.
        assertEquals(0, oldQuery.observerCount)
        assertNull(client.queryCache.find(QueryFilters(queryKey = oldKey)))
        assertTrue(observer.getQueries().none { it === oldQuery })
        assertTrue(observer.getObservers().none { it.currentQuery === oldQuery })
        handle.dispose()
    }
}

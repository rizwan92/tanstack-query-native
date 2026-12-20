package querynative

import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotSame
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes

/** One test per SPEC §12 item (W2-01…W2-16). */
@OptIn(ExperimentalCoroutinesApi::class)
class Wave2Test {

    private val key = queryKeyOf("w2")

    @Test
    fun W2_01_staleTimeStaticFunctionAndInfinite() = runTest {
        val client = testClient()
        var calls = 0
        val static = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Static) { ++calls })
        assertTrue(static.result.value.isStale) // no data: stale even when static
        static.subscribe()
        runCurrent()
        assertEquals(1, calls)
        assertFalse(static.result.value.isStale)

        // Static: never stale, even after invalidation; invalidate and refetchQueries skip it.
        client.invalidateQueries(QueryFilters(queryKey = key))
        assertFalse(static.result.value.isStale)
        client.refetchQueries()
        assertEquals(1, calls)
        // ...but fetchQuery with another stale time still refetches.
        assertEquals(2, client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Zero) { ++calls }))

        // Infinite: stale only by invalidation.
        val other = queryKeyOf("w2", "infinite")
        val infinite = QueryObserver(client, QueryOptions(other, staleTime = StaleTime.Infinite) { "data" })
        infinite.subscribe()
        runCurrent()
        assertFalse(infinite.result.value.isStale)
        client.invalidateQueries(QueryFilters(queryKey = other), refetchType = RefetchType.None)
        assertTrue(infinite.result.value.isStale)

        // A function gets the query and may return any stale time.
        val seen = mutableListOf<QueryKey>()
        val fn = QueryObserver(
            client,
            QueryOptions(queryKeyOf("w2", "fn"), staleTime = StaleTime { q -> seen += q.queryKey; StaleTime(10.milliseconds) }) { "data" },
        )
        fn.subscribe()
        runCurrent()
        assertFalse(fn.result.value.isStale)
        advance(10)
        assertTrue(fn.result.value.isStale)
        assertEquals(queryKeyOf("w2", "fn"), seen.first())
    }

    @Test
    fun W2_02_functionOptionsAreEvaluatedWithTheQuery() = runTest {
        val client = testClient()
        var enabled = false
        var calls = 0
        var initialCalls = 0
        var refetchFocus: RefetchMode = RefetchMode.Never
        val observer = QueryObserver(
            client,
            QueryOptions(
                key,
                enabledFn = { enabled },
                refetchOnFocus = RefetchMode { refetchFocus },
                refetchIntervalFn = { q -> if (q.state.value.data == 1) 20.milliseconds else null },
                initialDataFn = { initialCalls++; 0 },
                initialDataUpdatedAtFn = { 5L },
            ) { ++calls },
        )
        assertEquals(1, initialCalls)
        assertEquals(0, observer.result.value.data)
        assertEquals(5L, client.queryState(key)!!.dataUpdatedAt)
        observer.subscribe()
        runCurrent()
        assertEquals(0, calls) // enabledFn says no
        assertFalse(observer.result.value.isEnabled)

        enabled = true
        observer.refetch()
        runCurrent()
        assertEquals(1, calls)
        advance(20) // the interval function now returns 20 ms
        assertEquals(2, calls)
        advance(40) // data is 2: no more polling
        assertEquals(2, calls)

        client.focusManager.setFocused(false)
        client.focusManager.setFocused(true)
        runCurrent()
        assertEquals(2, calls) // RefetchMode function says never
        refetchFocus = RefetchMode.Always
        client.focusManager.setFocused(false)
        client.focusManager.setFocused(true)
        runCurrent()
        assertEquals(3, calls)
        assertEquals(1, initialCalls)
    }

    @Test
    fun W2_03_skipTokenNeverFetches() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions<String>(key, queryFn = skipToken))
        observer.subscribe()
        runCurrent()
        with(observer.result.value) {
            assertEquals(QueryStatus.Pending, status)
            assertEquals(FetchStatus.Idle, fetchStatus)
            assertFalse(isEnabled)
        }
        client.invalidateQueries(refetchType = RefetchType.All)
        client.resetQueries()
        client.refetchQueries()
        assertEquals(FetchStatus.Idle, observer.result.value.fetchStatus)
        assertEquals(0, client.queryState(key)!!.errorUpdateCount)

        assertFailsWith<MissingQueryFunctionException> { client.fetchQuery(QueryOptions<String>(key, queryFn = skipToken)) }
        client.setQueryData<String>(key) { "cached" }
        assertEquals("cached", client.fetchQuery(QueryOptions<String>(key, staleTime = StaleTime.Static, queryFn = skipToken)))
    }

    @Test
    fun W2_04_selectErrorsAndMemoisation() = runTest {
        val client = testClient()
        var selects = 0
        var fail = false
        val select: (Int) -> String = { n -> selects++; if (fail) throw Boom("select") else "n$n" }
        var value = 1
        val observer = QueryObserver(client, QueryOptions(key, retry = RetryPolicy.Never) { value }, select)
        observer.subscribe()
        runCurrent()
        assertEquals("n1", observer.result.value.data)
        assertEquals(1, selects)
        observer.refetchAsync() // equal data keeps its instance: select does not run again
        assertEquals(1, selects)

        fail = true
        value = 2
        observer.refetchAsync()
        with(observer.result.value) {
            assertEquals(QueryStatus.Error, status)
            assertEquals("select", error?.message)
            assertEquals("n1", data) // last good selected data
        }
        fail = false
        value = 3
        observer.refetchAsync()
        assertEquals(QueryStatus.Success, observer.result.value.status)
        assertEquals("n3", observer.result.value.data)
        assertNull(observer.result.value.error)
    }

    @Test
    fun W2_04_fetchQuerySelectKeepsRawDataInTheCache() = runTest {
        val client = testClient()
        assertEquals(4, client.fetchQuery(QueryOptions(key) { "data" }) { it.length })
        assertEquals("data", client.getQueryData<String>(key))
        val pagesKey = queryKeyOf("w2", "pages")
        val pages = InfiniteQueryOptions<Int, Int>(pagesKey, initialPageParam = 1, getNextPageParam = { _, _, _, _ -> null }) { it.pageParam * 10 }
        assertEquals(listOf(20), client.fetchInfiniteQuery(pages) { data -> data.pages.map { it * 2 } })
        assertEquals(InfiniteData(listOf(10), listOf(1)), client.getQueryData<InfiniteData<Int, Int>>(pagesKey))
    }

    @Test
    fun W2_05_throwOnError() = runTest {
        val client = testClient()
        val observer = QueryObserver(client, QueryOptions<String>(key, retry = RetryPolicy.Never, throwOnErrorFn = { e, _ -> e is Boom }) { throw Boom() })
        assertTrue(observer.refetchAsync().isError) // default: the error is in the result
        assertFailsWith<Boom> { observer.refetchAsync(throwOnError = true) }
        assertTrue(observer.shouldThrowError())
        assertFailsWith<Boom> { client.refetchQueries(QueryFilters(queryKey = key), throwOnError = true) }
        client.refetchQueries(QueryFilters(queryKey = key)) // no throw by default

        val quiet = QueryObserver(client, QueryOptions<String>(queryKeyOf("quiet"), retry = RetryPolicy.Never) { throw Boom() })
        quiet.refetchAsync()
        assertFalse(quiet.shouldThrowError())
    }

    @Test
    fun W2_05_resetQueriesThrowOnError() = runTest {
        val client = testClient()
        val resetKey = queryKeyOf("w2", "reset")
        val observer = QueryObserver(client, QueryOptions<String>(resetKey, retry = RetryPolicy.Never) { throw Boom() })
        observer.subscribe()
        runCurrent()
        assertFailsWith<Boom> { client.resetQueries(QueryFilters(queryKey = resetKey), throwOnError = true) }
        client.resetQueries(QueryFilters(queryKey = resetKey)) // no throw by default
        assertTrue(observer.result.value.isError)
    }

    @Test
    fun W2_06_metaOnQueriesMutationsAndContexts() = runTest {
        val client = testClient()
        client.setQueryDefaults(key, QueryDefaults(meta = mapOf("from" to "defaults")))
        var seen: QueryFunctionContext? = null
        client.fetchQuery(QueryOptions(key) { seen = it; "data" })
        assertEquals(mapOf("from" to "defaults"), seen!!.meta)
        assertSame(client, seen!!.client)
        assertEquals(key, seen!!.queryKey)
        val query = client.findQueries(QueryFilters(queryKey = key)).single()
        assertEquals(mapOf("from" to "defaults"), query.meta)
        client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Zero, meta = mapOf("from" to "call")) { seen = it; "data" })
        assertEquals(mapOf("from" to "call"), seen!!.meta)
        assertEquals(mapOf("from" to "call"), query.meta)

        val mutationKey = queryKeyOf("save")
        val contexts = mutableListOf<MutationFunctionContext>()
        val observer = client.mutation(
            MutationOptions<String, String, Unit>(
                mutationKey = mutationKey,
                meta = mapOf("m" to 1),
                onSuccess = { _, _, _ -> contexts += this },
            ) { vars -> contexts += this; vars },
        )
        observer.mutateAsync("x")
        assertEquals(2, contexts.size)
        contexts.forEach {
            assertEquals(mapOf("m" to 1), it.meta)
            assertEquals(mutationKey, it.mutationKey)
            assertSame(client, it.client)
        }
    }

    @Test
    fun W2_07_offlineFirstRunsTheFirstAttemptOffline() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        online.setOnline(false)
        var calls = 0
        val observer = QueryObserver(
            client,
            QueryOptions(key, networkMode = NetworkMode.OfflineFirst, retryDelay = RetryDelay.fixed(10.milliseconds)) {
                calls++
                if (calls == 1) throw Boom() else "data"
            },
        )
        observer.subscribe()
        assertEquals(FetchStatus.Fetching, observer.result.value.fetchStatus)
        runCurrent()
        assertEquals(1, calls)
        advance(100)
        assertEquals(1, calls)
        assertEquals(FetchStatus.Paused, observer.result.value.fetchStatus) // the retry waits for the network
        online.setOnline(true)
        runCurrent()
        assertEquals(2, calls)
        assertEquals("data", observer.result.value.data)
    }

    @Test
    fun W2_08_retriesPauseWhileUnfocused() = runTest {
        val focus = FocusManager()
        val client = testClient(focus = focus)
        focus.setFocused(false)
        var calls = 0
        val result = async {
            client.fetchQuery(QueryOptions(key, retry = RetryPolicy.times(3), retryDelay = RetryDelay.fixed(1.milliseconds)) {
                calls++
                if (calls < 3) throw Boom() else "data$calls"
            })
        }
        advance(50)
        assertEquals(1, calls) // the first attempt runs unfocused; the retry pauses
        assertEquals(FetchStatus.Paused, client.queryState(key)!!.fetchStatus)
        focus.setFocused(true)
        advance(50)
        assertEquals("data3", result.await())

        // A cancelled retry never pauses.
        focus.setFocused(false)
        var other = 0
        val key2 = queryKeyOf("w2", "cancel")
        launch { runCatching { client.fetchQuery(QueryOptions<String>(key2, retry = RetryPolicy.times(1), retryDelay = RetryDelay.fixed(100.milliseconds)) { other++; throw Boom() }) } }
        runCurrent()
        client.cancelQueries(key2)
        advance(100)
        assertEquals(1, other)
        assertEquals(FetchStatus.Idle, client.queryState(key2)!!.fetchStatus)
    }

    @Test
    fun W2_09_retryAlwaysRetriesForever() = runTest {
        val client = testClient()
        var calls = 0
        val result = async {
            client.fetchQuery(QueryOptions(key, retry = RetryPolicy.Always, retryDelay = RetryDelay.fixed(1.milliseconds)) {
                if (++calls < 50) throw Boom() else "done"
            })
        }
        advance(100)
        assertEquals("done", result.await())
        assertEquals(50, calls)
    }

    @Test
    fun W2_10_retryOnMountFalseDoesNotRefetchAnError() = runTest {
        val client = testClient()
        var calls = 0
        val fn: suspend (QueryFunctionContext) -> String = { calls++; throw Boom() }
        val first = QueryObserver(client, QueryOptions(key, retry = RetryPolicy.Never, queryFn = fn))
        first.subscribe()
        runCurrent()
        first.unsubscribe()
        assertEquals(1, calls)
        QueryObserver(client, QueryOptions(key, retry = RetryPolicy.Never, retryOnMount = false, queryFn = fn)).subscribe()
        runCurrent()
        assertEquals(1, calls)
        QueryObserver(client, QueryOptions(key, retry = RetryPolicy.Never, queryFn = fn)).subscribe()
        runCurrent()
        assertEquals(2, calls) // default true
    }

    @Test
    fun W2_11_isFetchedAfterMountAndIsEnabled() = runTest {
        val client = testClient()
        client.setQueryData<String>(key) { "cached" }
        val observer = QueryObserver(client, QueryOptions(key) { "fresh" })
        with(observer.result.value) {
            assertTrue(isFetched)
            assertFalse(isFetchedAfterMount)
            assertTrue(isEnabled)
        }
        observer.subscribe()
        runCurrent()
        assertTrue(observer.result.value.isFetchedAfterMount)
        val disabled = QueryObserver(client, QueryOptions(key, enabled = false) { "fresh" })
        assertFalse(disabled.result.value.isEnabled)
        assertFalse(disabled.result.value.isFetchedAfterMount)
    }

    @Test
    fun W2_12_placeholderGetsPreviousDataAndQuery() = runTest {
        val client = testClient()
        val previous = mutableListOf<Pair<String?, QueryKey?>>()
        val placeholder: (String?, Query<String>?) -> String? = { data, query -> previous += data to query?.queryKey; data }
        val observer = QueryObserver(client, QueryOptions(queryKeyOf("a"), placeholderData = placeholder) { delay(10); "A" })
        observer.subscribe()
        advance(10)
        observer.setOptions(QueryOptions(queryKeyOf("b"), placeholderData = placeholder) { delay(10); "B" })
        with(observer.result.value) {
            assertEquals("A", data)
            assertTrue(isPlaceholderData)
        }
        assertEquals("A" to queryKeyOf("a"), previous.last())
        assertEquals(null to null, previous.first())
    }

    @Test
    fun W2_13_structuralSharing() = runTest {
        data class Box(val list: List<Int>)
        val client = testClient()
        val first = Box(listOf(1, 2))
        client.setQueryData<Box>(key) { first }
        client.setQueryData<Box>(key) { Box(listOf(1, 2)) }
        assertSame(first, client.getQueryData<Box>(key)) // equal: old instance kept

        val off = queryKeyOf("off")
        client.setQueryDefaults(off, QueryDefaults(structuralSharing = false))
        val a = Box(listOf(1))
        val b = Box(listOf(1))
        client.setQueryData<Box>(off) { a }
        client.setQueryData<Box>(off) { b }
        assertSame(b, client.getQueryData<Box>(off))

        val custom = queryKeyOf("custom")
        client.setQueryDefaults(custom, QueryDefaults(structuralSharingFn = { old, new -> if (old != null) old else new }))
        client.setQueryData<Box>(custom) { a }
        client.setQueryData<Box>(custom) { Box(listOf(9)) }
        assertSame(a, client.getQueryData<Box>(custom))

        // Lists and maps share their unchanged parts.
        val prev = mapOf("x" to listOf(1), "y" to listOf(2))
        val next = replaceEqualDeep(prev, mapOf("x" to listOf(1), "y" to listOf(3)))
        assertNotSame(prev, next)
        assertSame(prev["x"], next["x"])
    }

    @Test
    fun W2_14_queryHashAndQueryKeyHashFn() = runTest {
        val client = testClient()
        client.setQueryData<String>(queryKeyOf("todos", mapOf("page" to 1, "done" to false))) { "data" }
        val query = client.findQueries().single()
        assertEquals("""["todos",{"done":false,"page":1}]""", query.queryHash)
        assertEquals(query.queryHash, hashQueryKey(queryKeyOf("todos", mapOf("done" to false, "page" to 1))))

        val byId: (QueryKey) -> String = { "user-" + it.parts[1] }
        val a = QueryObserver(client, QueryOptions(queryKeyOf("user", 1, "v1"), queryKeyHashFn = byId) { "a" })
        val b = QueryObserver(client, QueryOptions(queryKeyOf("user", 1, "v2"), queryKeyHashFn = byId) { "b" })
        assertSame(a.currentQuery, b.currentQuery) // same hash: same entry
        assertEquals("user-1", a.currentQuery.queryHash)
    }

    @Test
    fun W2_15_negativeDurationsAreRejected() {
        assertFailsWith<IllegalArgumentException> { StaleTime((-1).milliseconds) }
        assertFailsWith<IllegalArgumentException> { QueryOptions<String>(key, gcTime = (-1).milliseconds) }
        assertFailsWith<IllegalArgumentException> { QueryOptions<String>(key, refetchInterval = (-1).minutes) }
        assertFailsWith<IllegalArgumentException> { QueryDefaults(gcTime = (-1).milliseconds) }
        assertFailsWith<IllegalArgumentException> { RetryDelay.fixed((-1).milliseconds) }
        QueryOptions<String>(key, staleTime = StaleTime.Zero, gcTime = 0.milliseconds, refetchInterval = 0.milliseconds)
    }

    @Test
    fun W2_16_refetchIntervalInBackground() = runTest {
        val focus = FocusManager()
        val client = testClient(focus = focus)
        focus.setFocused(false)
        var calls = 0
        QueryObserver(client, QueryOptions(key, refetchInterval = 10.milliseconds) { ++calls }).subscribe()
        var background = 0
        QueryObserver(client, QueryOptions(queryKeyOf("bg"), refetchInterval = 10.milliseconds, refetchIntervalInBackground = true) { ++background }).subscribe()
        runCurrent()
        advance(30)
        assertEquals(1, calls) // D06: no polling while unfocused
        assertEquals(4, background)
    }

    @Test
    fun W2_03_skipTokenWorksForInfiniteQueries() = runTest {
        val client = testClient()
        val options = InfiniteQueryOptions<String, Int>(
            queryKey = key,
            initialPageParam = 0,
            getNextPageParam = { _, _, _, _ -> null },
            queryFn = skipToken,
        )
        backgroundScope.launch(start = CoroutineStart.UNDISPATCHED) { client.watchInfinite(options).collect {} }
        runCurrent()
        assertEquals(FetchStatus.Idle, client.queryState(key)!!.fetchStatus)
        assertFailsWith<MissingQueryFunctionException> { client.fetchInfiniteQuery(options) }
    }
}

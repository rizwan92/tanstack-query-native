package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds

/** SPEC §5 B23–B32: defaults and client methods. */
@OptIn(ExperimentalCoroutinesApi::class)
class ClientMethodsTest {

    @Test
    fun B23_queryDefaultsByKeyPrefixIncludingQueryFn() = runTest {
        val client = testClient(DefaultOptions(queries = QueryDefaults(staleTime = StaleTime(1.seconds), gcTime = 1.minutes)))
        client.setQueryDefaults(queryKeyOf("todos"), QueryDefaults(queryFn = { ctx -> "todo ${ctx.queryKey.parts[1]}" }, staleTime = StaleTime(2.seconds)))
        client.setQueryDefaults(queryKeyOf("todos", 1), QueryDefaults(staleTime = StaleTime(3.seconds)))

        val observer = QueryObserver(client, QueryOptions<String>(queryKeyOf("todos", 7)))
        observer.subscribe()
        runCurrent()
        assertEquals("todo 7", observer.result.value.data)

        // client defaults < matching query defaults (registration order) < call options
        assertEquals(StaleTime(2.seconds), client.resolve(QueryOptions<String>(queryKeyOf("todos", 7))).staleTime)
        assertEquals(StaleTime(3.seconds), client.resolve(QueryOptions<String>(queryKeyOf("todos", 1))).staleTime)
        assertEquals(StaleTime(4.seconds), client.resolve(QueryOptions<String>(queryKeyOf("todos", 1), staleTime = StaleTime(4.seconds))).staleTime)
        assertEquals(1.minutes, client.resolve(QueryOptions<String>(queryKeyOf("todos", 1))).gcTime)
        assertEquals(StaleTime(1.seconds), client.resolve(QueryOptions<String>(queryKeyOf("other"))).staleTime)
    }

    @Test
    fun B24_getQueryDataNeverFetches() = runTest {
        val client = testClient()
        assertNull(client.getQueryData<String>(queryKeyOf("missing")))
        assertTrue(client.findQueries().isEmpty())
        client.setQueryData<String>(queryKeyOf("k")) { "v" }
        assertEquals("v", client.getQueryData<String>(queryKeyOf("k")))
    }

    @Test
    fun B25_setQueryDataWritesNow() = runTest {
        val client = testClient()
        val key = queryKeyOf("k")
        client.setQueryData<List<Int>>(key) { old -> assertNull(old); listOf(1) }
        val state = client.getQueryState<List<Int>>(key)!!
        assertEquals(QueryStatus.Success, state.status)
        assertEquals(client.clock.now(), state.dataUpdatedAt)

        // error and invalidation are cleared
        val failing = QueryObserver(client, QueryOptions<List<Int>>(key, retry = RetryPolicy.Never) { throw Boom() })
        failing.subscribe()
        runCurrent()
        launch { client.invalidateQueries(QueryFilters(queryKey = key), refetchType = RefetchType.None) }
        runCurrent()
        assertTrue(client.getQueryState<List<Int>>(key)!!.isInvalidated)
        assertEquals(QueryStatus.Error, client.getQueryState<List<Int>>(key)!!.status)

        advance(10)
        val result = client.setQueryData<List<Int>>(key) { old -> old!! + 2 }
        assertEquals(listOf(1, 2), result)
        with(client.getQueryState<List<Int>>(key)!!) {
            assertEquals(QueryStatus.Success, status)
            assertNull(error)
            assertFalse(isInvalidated)
            assertEquals(client.clock.now(), dataUpdatedAt)
        }
        assertEquals(listOf(1, 2), failing.result.value.data)

        // returning null leaves the query unchanged
        val before = client.getQueryState<List<Int>>(key)
        client.setQueryData<List<Int>>(key) { null }
        assertSame(before, client.getQueryState<List<Int>>(key))
        client.setQueryData<String>(queryKeyOf("never-created")) { null }
        assertNull(client.getQueryState<String>(queryKeyOf("never-created")))
    }

    @Test
    fun B26_fetchPrefetchAndEnsure() = runTest {
        val client = testClient()
        val api = FakeApi(latency = 0)
        val key = queryKeyOf("k")
        assertEquals("v1", client.fetchQuery(QueryOptions(key, staleTime = StaleTime(1.minutes)) { api.get() }))
        assertEquals("v1", client.fetchQuery(QueryOptions(key, staleTime = StaleTime(1.minutes)) { api.get() })) // fresh
        assertEquals(1, api.calls)
        assertEquals("v2", client.fetchQuery(QueryOptions(key) { api.get() })) // stale
        assertFailsWith<Boom> {
            client.fetchQuery(QueryOptions<String>(queryKeyOf("bad"), retry = RetryPolicy.Never) { throw Boom() })
        }

        client.prefetchQuery(QueryOptions<String>(queryKeyOf("bad2"), retry = RetryPolicy.Never) { throw Boom() })
        client.prefetchQuery(QueryOptions(queryKeyOf("p")) { "prefetched" })
        assertEquals("prefetched", client.getQueryData<String>(queryKeyOf("p")))

        advance(10_000)
        assertEquals("v2", client.ensureQueryData(QueryOptions(key) { api.get() })) // stale but cached
        assertEquals(2, api.calls)
        assertEquals("new", client.ensureQueryData(QueryOptions(queryKeyOf("e")) { "new" }))
    }

    @Test
    fun B27_invalidateMarksAndRefetchesActiveAndWaits() = runTest {
        val client = testClient()
        val activeApi = FakeApi()
        val inactiveApi = FakeApi()
        val active = QueryObserver(client, QueryOptions(queryKeyOf("todos", 1), staleTime = StaleTime.Infinite) { activeApi.get() })
        active.subscribe()
        val inactiveOptions = QueryOptions(queryKeyOf("todos", 2), staleTime = StaleTime.Infinite) { inactiveApi.get() }
        launch { client.fetchQuery(inactiveOptions) }
        advance(100)

        val done = async { client.invalidateQueries(queryKeyOf("todos")) }
        runCurrent()
        assertTrue(client.getQueryState<String>(queryKeyOf("todos", 2))!!.isInvalidated)
        assertTrue(active.result.value.isFetching)
        assertFalse(done.isCompleted)
        advance(100)
        assertTrue(done.isCompleted)
        assertEquals("v2", active.result.value.data)
        assertEquals(1, inactiveApi.calls)

        launch { client.invalidateQueries(QueryFilters(queryKey = queryKeyOf("todos")), refetchType = RefetchType.All) }
        advance(100)
        assertEquals(2, inactiveApi.calls)
        assertEquals(3, activeApi.calls)

        launch { client.invalidateQueries(QueryFilters(queryKey = queryKeyOf("todos")), refetchType = RefetchType.Inactive) }
        advance(100)
        assertEquals(3, inactiveApi.calls)
        assertEquals(3, activeApi.calls)

        launch { client.invalidateQueries(QueryFilters(queryKey = queryKeyOf("todos")), refetchType = RefetchType.None) }
        advance(100)
        assertEquals(3, activeApi.calls)
        assertTrue(active.result.value.isStale)
    }

    @Test
    fun B28_refetchQueriesDoesNotInvalidate() = runTest {
        val client = testClient()
        val api = FakeApi()
        val inactiveApi = FakeApi()
        val observer = QueryObserver(client, QueryOptions(queryKeyOf("a"), staleTime = StaleTime.Infinite) { api.get() })
        observer.subscribe()
        launch { client.fetchQuery(QueryOptions(queryKeyOf("b")) { inactiveApi.get() }) }
        advance(100)

        launch { client.refetchQueries(QueryFilters(type = QueryTypeFilter.Active)) }
        runCurrent()
        assertTrue(observer.result.value.isFetching)
        assertFalse(client.getQueryState<String>(queryKeyOf("a"))!!.isInvalidated)
        advance(100)
        assertEquals("v2", observer.result.value.data)
        assertFalse(observer.result.value.isStale)
        assertEquals(1, inactiveApi.calls)
    }

    @Test
    fun B29_removeQueriesDropsEntries() = runTest {
        val client = testClient()
        val api = FakeApi()
        val observer = QueryObserver(client, QueryOptions(queryKeyOf("a", 1)) { api.get() })
        observer.subscribe()
        advance(100)
        client.setQueryData<String>(queryKeyOf("b")) { "other" }
        client.setQueryData<String>(queryKeyOf("a", 2)) { "inactive" }
        client.removeQueries(QueryFilters(queryKey = queryKeyOf("a")))
        assertNull(client.getQueryData<String>(queryKeyOf("a", 1)))
        assertNull(client.getQueryState<String>(queryKeyOf("a", 2)))
        assertEquals("other", client.getQueryData<String>(queryKeyOf("b")))
        // D03: the observer is on a fresh pending query and the mount rule refetches it.
        assertTrue(observer.result.value.isLoading)
        assertNull(observer.result.value.data)
        advance(100)
        assertEquals("v2", observer.result.value.data)
    }

    @Test
    fun B30_resetQueriesRestoresInitialStateAndRefetchesActive() = runTest {
        val client = testClient()
        val api = FakeApi()
        val withInitial = QueryObserver(client, QueryOptions(queryKeyOf("i"), staleTime = StaleTime.Infinite, initialData = "init") { api.get() })
        withInitial.subscribe()
        val plain = QueryObserver(client, QueryOptions(queryKeyOf("p")) { api.get() })
        plain.subscribe()
        advance(100)
        client.setQueryData<String>(queryKeyOf("i")) { "changed" }

        launch { client.resetQueries() }
        runCurrent()
        assertEquals("init", withInitial.result.value.data)
        assertTrue(withInitial.result.value.isFetching)
        assertTrue(plain.result.value.isLoading)
        assertNull(plain.result.value.data)
        advance(100)
        assertTrue(withInitial.result.value.data!!.startsWith("v"))
        assertTrue(plain.result.value.data!!.startsWith("v"))
    }

    @Test
    fun B31_filtersCombineAllConditions() = runTest {
        val client = testClient()
        val active = QueryObserver(client, QueryOptions(queryKeyOf("todos", 1), staleTime = StaleTime.Infinite) { "a" })
        active.subscribe()
        runCurrent()
        client.setQueryData<String>(queryKeyOf("todos", 2)) { "b" }
        client.setQueryData<String>(queryKeyOf("users")) { "c" }
        // Without observers only invalidation (or no data) makes a query stale (D32).
        client.invalidateQueries(QueryFilters(queryKey = queryKeyOf("todos", 2), exact = true), refetchType = RefetchType.None)

        fun keys(filters: QueryFilters) = client.findQueries(filters).map { it.queryKey }.toSet()

        assertEquals(setOf(queryKeyOf("todos", 1), queryKeyOf("todos", 2)), keys(QueryFilters(queryKey = queryKeyOf("todos"))))
        assertEquals(emptySet(), keys(QueryFilters(queryKey = queryKeyOf("todos"), exact = true)))
        assertEquals(setOf(queryKeyOf("todos", 1)), keys(QueryFilters(type = QueryTypeFilter.Active)))
        assertEquals(setOf(queryKeyOf("todos", 2), queryKeyOf("users")), keys(QueryFilters(type = QueryTypeFilter.Inactive)))
        assertEquals(setOf(queryKeyOf("todos", 1), queryKeyOf("users")), keys(QueryFilters(stale = false)))
        assertEquals(setOf(queryKeyOf("todos", 2)), keys(QueryFilters(queryKey = queryKeyOf("todos"), stale = true)))
        assertEquals(
            setOf(queryKeyOf("users")),
            keys(QueryFilters(type = QueryTypeFilter.Inactive, predicate = { it.state.value.data == "c" })),
        )
    }

    @Test
    fun B32_isFetchingAndIsMutatingAreObservableCounts() = runTest {
        val client = testClient()
        val fetching = record(client.watchIsFetching())
        val mutating = record(client.watchIsMutating())
        val a = QueryObserver(client, QueryOptions(queryKeyOf("a")) { FakeApi().get() })
        val b = QueryObserver(client, QueryOptions(queryKeyOf("b")) { FakeApi(latency = 200).get() })
        a.subscribe()
        b.subscribe()
        assertEquals(2, client.isFetching())
        assertEquals(1, client.isFetching(QueryFilters(queryKey = queryKeyOf("a"))))
        advance(100)
        assertEquals(1, client.isFetching())
        advance(100)
        assertEquals(0, client.isFetching())
        assertEquals(listOf(0, 1, 2, 1, 0), fetching)

        val mutation = client.mutation(MutationOptions<String, Unit, Unit>(mutationKey = queryKeyOf("m")) { FakeApi().get() })
        mutation.mutate(Unit)
        assertEquals(1, client.isMutating())
        assertEquals(0, client.isMutating(MutationFilters(mutationKey = queryKeyOf("other"))))
        advance(100)
        assertEquals(0, client.isMutating())
        assertEquals(listOf(0, 1, 0), mutating)
    }
}

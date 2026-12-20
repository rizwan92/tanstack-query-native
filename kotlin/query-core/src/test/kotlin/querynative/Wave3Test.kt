package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds

/** One test per SPEC §13 item (W3-01…W3-14). */
@OptIn(ExperimentalCoroutinesApi::class)
class Wave3Test {

    private val key = queryKeyOf("w3")

    @Test
    fun W3_01_publicQueryCache() = runTest {
        val client = testClient()
        val cache = client.queryCache
        val built = cache.build(QueryOptions<String>(key))
        assertSame(built, cache.build(QueryOptions<String>(key))) // get or create
        client.setQueryData<String>(queryKeyOf("w3", 1)) { "one" }
        assertSame(built, cache.find(QueryFilters(queryKey = key))) // exact by default
        assertEquals(2, cache.findAll(QueryFilters(queryKey = key)).size) // prefix by default
        assertEquals(2, cache.getAll().size)
        assertSame(built, cache.get(built.queryHash))
        cache.remove(built)
        assertNull(cache.find(QueryFilters(queryKey = key)))
        cache.clear()
        assertTrue(cache.getAll().isEmpty())
        assertEquals("custom", cache.build(QueryOptions<String>(key, queryHash = "custom")).queryHash)
    }

    @Test
    fun W3_02_queryCacheEvents() = runTest {
        val client = testClient()
        val events = mutableListOf<String>()
        val handle = client.queryCache.subscribe { events += it::class.simpleName!! + ((it as? QueryCacheEvent.Updated)?.action ?: "") }
        val observer = QueryObserver(client, QueryOptions(key) { delay(10); "data" })
        observer.subscribe()
        advance(10)
        client.invalidateQueries(QueryFilters(queryKey = key), refetchType = RefetchType.None)
        observer.setOptions(QueryOptions(key, staleTime = StaleTime.Infinite) { "data" })
        observer.unsubscribe()
        client.removeQueries()
        handle.dispose()
        assertEquals(
            listOf(
                "Added", "ObserverResultsUpdated", "ObserverAdded",
                "ObserverResultsUpdated", "UpdatedFetch",
                "ObserverResultsUpdated", "UpdatedSuccess",
                "UpdatedInvalidate", // the result is still stale (staleTime 0): no observer change
                "ObserverOptionsUpdated",
                "ObserverRemoved", "Removed",
            ),
            events,
        )
    }

    @Test
    fun W3_03_queryCacheCallbacks() = runTest {
        val calls = mutableListOf<String>()
        val cache = QueryCache(
            onSuccess = { data, query -> calls += "success $data ${query.queryKey}" },
            onError = { error, _ -> calls += "error ${error.message}" },
            onSettled = { data, error, query ->
                // Callbacks run after the state is written, before observers are notified.
                calls += "settled $data ${error?.message} ${query.state.value.status}"
            },
        )
        val client = testClient(queryCache = cache)
        assertEquals("ok", client.fetchQuery(QueryOptions(key) { "ok" }))
        assertFailsWith<Boom> { client.fetchQuery(QueryOptions<String>(queryKeyOf("w3", "e")) { throw Boom() }) }
        assertEquals(
            listOf("success ok [w3]", "settled ok null Success", "error boom", "settled null boom Error"),
            calls,
        )
    }

    @Test
    fun W3_04_publicMutationCacheAndEvents() = runTest {
        val client = testClient()
        val events = mutableListOf<String>()
        client.mutationCache.subscribe { events += it::class.simpleName!! + ((it as? MutationCacheEvent.Updated)?.action ?: "") }
        val mutation = client.mutationCache.build(MutationOptions<String, String, Unit>(mutationKey = queryKeyOf("m", 1)) { "$it!" })
        assertEquals(MutationStatus.Idle, mutation.state.value.status)
        assertSame(mutation, client.mutationCache.find(MutationFilters(mutationKey = queryKeyOf("m", 1))))
        assertNull(client.mutationCache.find(MutationFilters(mutationKey = queryKeyOf("m"))))
        assertEquals(listOf(mutation), client.mutationCache.findAll(MutationFilters(mutationKey = queryKeyOf("m"))))
        assertEquals("go!", mutation.execute("go"))
        val observer = client.mutation(MutationOptions<String, String, Unit> { it })
        mutation.addObserver(observer)
        mutation.removeObserver(observer)
        client.mutationCache.remove(mutation)
        assertTrue(client.mutationCache.getAll().isEmpty())
        assertEquals(
            listOf("Added", "UpdatedPending", "UpdatedSuccess", "ObserverAdded", "ObserverRemoved", "Removed"),
            events,
        )
    }

    @Test
    fun W3_05_mutationCacheCallbacksAreAwaitedBeforeOptionHooks() = runTest {
        val order = mutableListOf<String>()
        val cache = MutationCache(
            onMutate = { v, _ -> delay(5); order += "cache onMutate $v" },
            onSuccess = { d, _, _, _ -> delay(5); order += "cache onSuccess $d" },
            onError = { e, _, _, _ -> order += "cache onError ${e.message}" },
            onSettled = { d, e, _, _, m -> order += "cache onSettled $d ${e?.message} ${m.mutationKey}" },
        )
        val client = testClient(mutationCache = cache)
        val observer = client.mutation(
            MutationOptions<String, String, String>(
                mutationKey = queryKeyOf("m"),
                onMutate = { order += "onMutate"; "ctx" },
                onSuccess = { _, _, _ -> order += "onSuccess" },
                onSettled = { _, _, _, _ -> order += "onSettled" },
            ) { "data" },
        )
        observer.mutateAsync("v")
        assertEquals(
            listOf("cache onMutate v", "onMutate", "cache onSuccess data", "onSuccess", "cache onSettled data null [m]", "onSettled"),
            order,
        )
    }

    @Test
    fun W3_06_mutationGcTimeAndMutationState() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, Unit>(gcTime = 10.milliseconds) { delay(5); it })
        val states = record(client.watchMutationState { it.state.value.status })
        observer.subscribe()
        observer.mutate("a")
        runCurrent()
        assertEquals(1, client.isMutating())
        advance(5)
        assertEquals(0, client.isMutating()) // finished mutations do not count
        assertEquals(listOf(MutationStatus.Success), client.mutationState { it.state.value.status })
        advance(100)
        assertEquals(1, client.mutationCache.getAll().size) // kept while subscribed
        observer.unsubscribe()
        advance(9)
        assertEquals(1, client.mutationCache.getAll().size)
        advance(1)
        assertTrue(client.mutationCache.getAll().isEmpty())
        assertEquals(emptyList(), states.first())
        assertTrue(listOf(MutationStatus.Success) in states)
        assertEquals(emptyList(), states.last())
    }

    @Test
    fun W3_06_builtIdleMutationIsCollectedAndPendingOneIsKept() = runTest {
        val client = testClient()
        client.mutationCache.build(MutationOptions<String, String, Unit>(gcTime = 10.milliseconds) { it })
        advance(9)
        assertEquals(1, client.mutationCache.getAll().size)
        advance(1)
        assertTrue(client.mutationCache.getAll().isEmpty()) // never run, still collected

        val observer = client.mutation(MutationOptions<String, String, Unit>(gcTime = 10.milliseconds) { delay(50); it })
        observer.mutate("a")
        advance(20) // timer fired while pending: kept
        assertEquals(1, client.mutationCache.getAll().size)
        advance(30) // settles, timer restarts
        assertEquals(1, client.mutationCache.getAll().size)
        advance(10)
        assertTrue(client.mutationCache.getAll().isEmpty())
    }

    @Test
    fun W3_07_getAndSetQueriesData() = runTest {
        val client = testClient()
        client.setQueryData<Int>(queryKeyOf("w3", 1)) { 1 }
        client.setQueryData<Int>(queryKeyOf("w3", 2)) { 2 }
        client.queryCache.build(QueryOptions<Int>(queryKeyOf("w3", 3)))
        assertEquals(
            listOf(queryKeyOf("w3", 1) to 1, queryKeyOf("w3", 2) to 2, queryKeyOf("w3", 3) to null),
            client.getQueriesData(QueryFilters(queryKey = key)),
        )
        val result = client.setQueriesData<Int>(QueryFilters(queryKey = key)) { it?.plus(10) }
        assertEquals(listOf(queryKeyOf("w3", 1) to 11, queryKeyOf("w3", 2) to 12, queryKeyOf("w3", 3) to null), result)
        assertTrue(client.setQueriesData<Int>(QueryFilters(queryKey = queryKeyOf("none"))) { 1 }.isEmpty())
        assertNull(client.getQueryData<Int>(queryKeyOf("none")))
    }

    @Test
    fun W3_08_defaultsGetters() = runTest {
        val client = testClient(defaults = DefaultOptions(queries = QueryDefaults(staleTime = StaleTime.Infinite)))
        client.setQueryDefaults(queryKeyOf("w3"), QueryDefaults(gcTime = 1.milliseconds, retry = RetryPolicy.Never))
        client.setQueryDefaults(queryKeyOf("w3", 1), QueryDefaults(gcTime = 2.milliseconds))
        val defaults = client.getQueryDefaults(queryKeyOf("w3", 1))
        assertEquals(2.milliseconds, defaults.gcTime)
        assertSame(RetryPolicy.Never, defaults.retry)
        assertNull(defaults.staleTime) // client defaults are not key defaults
        val options = client.defaultQueryOptions(QueryOptions<String>(queryKeyOf("w3", 1), gcTime = 3.milliseconds))
        assertEquals(3.milliseconds, options.gcTime)
        assertEquals(StaleTime.Infinite, options.staleTime)
        assertNull(options.networkMode)

        client.setMutationDefaults(queryKeyOf("m"), MutationOptions<Any?, Any?, Any?>(retry = RetryPolicy.Always))
        client.setMutationDefaults(queryKeyOf("m", 1), MutationOptions<Any?, Any?, Any?>(scope = "s"))
        val mutationDefaults = client.getMutationDefaults(queryKeyOf("m", 1))
        assertSame(RetryPolicy.Always, mutationDefaults.retry)
        assertEquals("s", mutationDefaults.scope)
        assertNull(client.getMutationDefaults(queryKeyOf("x")).retry)
    }

    @Test
    fun W3_09_cancelWithoutRevertKeepsTheState() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(key) { "old" })
        val pending = async { runCatching { client.fetchQuery(QueryOptions(key, staleTime = StaleTime.Zero) { delay(100); "new" }) } }
        runCurrent()
        client.setQueryData<String>(key) { "written during the fetch" }
        client.cancelQueries(QueryFilters(queryKey = key), revert = false)
        val state = client.getQueryState<String>(key)!!
        assertEquals("written during the fetch", state.data)
        assertEquals(QueryStatus.Success, state.status) // D30: no CancelledError in the state
        assertEquals(FetchStatus.Idle, state.fetchStatus)
        assertTrue(pending.await().isFailure)
    }

    @Test
    fun W3_10_infiniteImperativeCalls() = runTest {
        val client = testClient()
        var nextCalls = 0
        val options = InfiniteQueryOptions<String, Int>(
            queryKey = key,
            initialPageParam = 10,
            getNextPageParam = { _, _, last, _ -> nextCalls++; if (last >= 20) null else last + 5 },
            pages = 5,
        ) { "p${it.pageParam}" }
        client.prefetchInfiniteQuery(options)
        assertEquals(InfiniteData(listOf("p10", "p15", "p20"), listOf(10, 15, 20)), client.getQueryData<InfiniteData<String, Int>>(key))
        assertEquals(3, nextCalls)
        assertEquals(listOf("p10", "p15", "p20"), client.fetchInfiniteQuery(options.copy(staleTime = StaleTime.Infinite)).pages)

        // ensure: cached data now; revalidateIfStale refetches stale data in the background.
        var version = "old"
        val single = InfiniteQueryOptions<String, Int>(queryKeyOf("w3", "e"), 0, { _, _, _, _ -> null }) { delay(10); version }
        assertEquals(listOf("old"), client.ensureInfiniteQueryData(single).pages)
        version = "new"
        assertEquals(listOf("old"), client.ensureInfiniteQueryData(single, revalidateIfStale = true).pages)
        advance(10)
        assertEquals(listOf("new"), client.ensureInfiniteQueryData(single).pages)
        assertEquals("v", client.ensureQueryData(QueryOptions(queryKeyOf("w3", "q")) { "v" }))
    }

    @Test
    fun W3_11_managerEventSourcesAndSubscribable() {
        val focus = FocusManager()
        val log = mutableListOf<String>()
        var setFocused: ((Boolean) -> Unit)? = null
        focus.setEventListener { set -> setFocused = set; log += "setup"; { log += "cleanup" } }
        assertEquals(listOf("setup"), log) // runs at once
        setFocused!!(false)
        assertFalse(focus.isFocused)
        val a = focus.subscribe { }
        val b = focus.subscribe { }
        assertTrue(focus.hasListeners())
        a.dispose()
        assertEquals(listOf("setup"), log)
        b.dispose()
        assertEquals(listOf("setup", "cleanup"), log) // last listener left
        val c = focus.subscribe { }
        assertEquals(listOf("setup", "cleanup", "setup"), log) // setup kept for the next subscriber
        focus.setEventListener { log += "setup2"; null }
        assertEquals(listOf("setup", "cleanup", "setup", "cleanup", "setup2"), log) // replacing runs the old cleanup
        c.dispose()
        assertFalse(focus.hasListeners())
    }

    @Test
    fun W3_12_notifyManagerBatches() {
        val manager = NotifyManager()
        val delivered = mutableListOf<String>()
        val batches = mutableListOf<Int>()
        manager.setBatchNotifyFunction { batches += 1; it() }
        manager.schedule { delivered += "now" }
        assertFailsWith<IllegalStateException> {
            manager.batch {
                manager.schedule { delivered += "a" }
                manager.batch { manager.batchCalls<Int> { delivered += "b$it" }(1) }
                assertEquals(listOf("now"), delivered) // held until the outermost batch ends
                error("thrown")
            }
        }
        assertEquals(listOf("now", "a", "b1"), delivered)
        assertEquals(1, batches.size)
        val queued = mutableListOf<() -> Unit>()
        manager.setScheduler { queued += it }
        manager.schedule { delivered += "later" }
        assertEquals(3, delivered.size)
        queued.single()()
        assertEquals("later", delivered.last())
    }

    @Test
    fun W3_12_observerResultsAreDeliveredOncePerBatch() = runTest {
        val manager = NotifyManager()
        val client = testClient(notify = manager)
        val observer = QueryObserver(client, QueryOptions<String>(key, enabled = false))
        observer.subscribe()
        val results = record(observer.result)
        manager.batch {
            client.setQueryData<String>(key) { "a" }
            client.setQueryData<String>(key) { "b" }
            assertEquals("b", observer.getCurrentResult().data)
            assertNull(observer.result.value.data)
        }
        assertEquals(listOf(null, "b"), results.map { it.data })
    }

    @Test
    fun W3_13_optimisticResults() = runTest {
        val client = testClient()
        val options = QueryOptions(key) { delay(10); "data" }
        val observer = QueryObserver(client, options)
        val first = observer.getOptimisticResult(options)
        assertTrue(first.isLoading) // the first frame already shows the fetch that subscribing starts
        assertEquals(FetchStatus.Idle, client.getQueryState<String>(key)!!.fetchStatus) // nothing fetched
        val fetched = async { observer.fetchOptimistic(options) }
        advance(10)
        assertEquals("data", fetched.await().data)
        assertEquals("data", observer.getOptimisticResult(options).data)
        assertEquals("data", observer.getCurrentResult().data)
    }

    @Test
    fun W3_14_notifyOnChangeProps() = runTest {
        val client = testClient()
        client.setQueryData<String>(key) { "data" }
        var fetched = "data"
        val observer = QueryObserver(
            client,
            QueryOptions(key, notifyOnChangeProps = NotifyOnChangeProps(QueryResultProperty.Data)) { delay(10); fetched },
        )
        observer.subscribe()
        val results = record(observer.result)
        advance(10) // refetch on mount: isFetching changes, data does not
        assertEquals(1, results.size)
        assertEquals(FetchStatus.Idle, observer.getCurrentResult().fetchStatus)
        fetched = "new"
        observer.refetch()
        advance(10)
        assertEquals(listOf("data", "new"), results.map { it.data })

        // A function is checked on every change; All notifies on any change.
        var props: NotifyOnChangeProps = NotifyOnChangeProps.All
        observer.setOptions(QueryOptions(key, notifyOnChangeProps = NotifyOnChangeProps { props }) { delay(10); fetched })
        val before = results.size
        observer.refetch()
        runCurrent()
        assertEquals(before + 1, results.size) // fetchStatus change notifies with All
        props = NotifyOnChangeProps(QueryResultProperty.Data)
        advance(10)
        assertEquals(before + 1, results.size)
    }

    @Test
    fun W3_14_throwOnErrorAlwaysWatchesTheError() = runTest {
        val client = testClient()
        val observer = QueryObserver(
            client,
            QueryOptions<String>(
                key,
                retry = RetryPolicy.Never,
                throwOnError = true,
                notifyOnChangeProps = NotifyOnChangeProps(QueryResultProperty.Data),
            ) { throw Boom() },
        )
        val results = record(observer.result)
        observer.subscribe()
        runCurrent()
        assertTrue(results.last().error is Boom)
    }
}

package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes

/** One test (or a few) per SPEC §15 item (W5-01…W5-06). */
@OptIn(ExperimentalCoroutinesApi::class)
class Wave5Test {

    private val codec = JsonDehydratedStateCodec()

    private fun QueryClient.find(key: QueryKey): Query<*>? = queryCache.find(QueryFilters(queryKey = key))

    private fun pages(key: QueryKey, log: MutableList<Int>? = null) = InfiniteQueryOptions<Long, Long>(
        queryKey = key,
        initialPageParam = 0L,
        getNextPageParam = { last, _, _, _ -> last + 1 },
    ) { ctx -> log?.add(ctx.pageParam.toInt()); delay(10); ctx.pageParam }

    private suspend fun TestScope.seed(client: QueryClient) {
        client.fetchQuery(QueryOptions(queryKeyOf("todos"), meta = mapOf("screen" to "list")) { listOf("a", "b") })
        client.prefetchQuery(QueryOptions<String>(queryKeyOf("broken"), retry = RetryPolicy.Never) { throw Boom() })
        val loader = InfiniteQueryObserver(client, pages(queryKeyOf("feed")))
        loader.subscribe()
        advance(10)
        loader.fetchNextPage()
        advance(10)
        loader.unsubscribe()
    }

    @Test
    fun W5_01_dehydrateKeepsSuccessQueriesAndPausedMutationsByDefault() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        seed(client)
        client.mutationCache.build(MutationOptions<String, Unit, Unit>(mutationKey = queryKeyOf("done")) { "ok" }).execute(Unit)
        online.setOnline(false)
        client.mutation(MutationOptions<String, String, Unit>(mutationKey = queryKeyOf("add"), scope = "todos", meta = mapOf("m" to 1L)) { it })
            .mutate("new")
        runCurrent()

        val state = dehydrate(client)
        assertEquals(listOf(queryKeyOf("todos"), queryKeyOf("feed")), state.queries.map { it.queryKey })
        val todos = state.queries[0]
        assertEquals(hashQueryKey(queryKeyOf("todos")), todos.queryHash)
        assertEquals(mapOf("screen" to "list"), todos.meta)
        assertEquals(QueryType.Query, todos.queryType)
        assertEquals(QueryType.Infinite, state.queries[1].queryType)
        assertEquals(InfiniteData(listOf(0L, 1L), listOf(0L, 1L)), state.queries[1].state.data)
        val mutation = state.mutations.single()
        assertEquals(queryKeyOf("add"), mutation.mutationKey)
        assertEquals("todos", mutation.scope)
        assertEquals(mapOf("m" to 1L), mutation.meta)
        assertEquals("new", mutation.state.variables)
        assertTrue(mutation.state.isPaused)

        val custom = dehydrate(
            client,
            DehydrateOptions(
                shouldDehydrateQuery = { it.queryKey == queryKeyOf("broken") },
                shouldDehydrateMutation = { it.mutationKey == queryKeyOf("done") },
                serializeData = { "serialized" },
            ),
        )
        assertEquals(QueryStatus.Error, custom.queries.single().state.status)
        assertEquals("ok", custom.mutations.single().state.data)
        val serialized = dehydrate(client, DehydrateOptions(serializeData = { "s:$it" }))
        assertEquals("s:[a, b]", serialized.queries[0].state.data)
        assertEquals(listOf("a", "b"), client.getQueryData<List<String>>(queryKeyOf("todos"))) // the cache is untouched
    }

    @Test
    fun W5_02_hydrateCreatesIdleQueriesAndKeepsNewerData() = runTest {
        val source = testClient()
        seed(source)
        advance(100)
        source.fetchQuery(QueryOptions(queryKeyOf("newer")) { "from snapshot" })
        val snapshot = codec.decode(codec.encode(dehydrate(source)))

        val client = testClient()
        client.setQueryData<String>(queryKeyOf("todos")) { "local and newer" }
        client.setQueryData<String>(queryKeyOf("newer"), updatedAt = 1) { "local and older" }
        val gcTime = 1.hours
        hydrate(client, snapshot, HydrateOptions(queries = QueryDefaults(gcTime = gcTime), deserializeData = { if (it is String) "d:$it" else it }))

        assertEquals("local and newer", client.getQueryData<String>(queryKeyOf("todos")))
        assertEquals("d:from snapshot", client.getQueryData<String>(queryKeyOf("newer")))
        val feed = client.find(queryKeyOf("feed"))!!
        assertEquals(FetchStatus.Idle, feed.state.value.fetchStatus)
        assertEquals(QueryStatus.Success, feed.state.value.status)
        assertEquals(QueryType.Infinite, feed.queryType)
        assertEquals(gcTime, feed.options.gcTime)

        // An infinite query stays infinite: a refetch reloads both pages from the first param.
        val log = mutableListOf<Int>()
        val observer = InfiniteQueryObserver(client, pages(queryKeyOf("feed"), log))
        observer.subscribe()
        advance(20)
        assertEquals(listOf(0, 1), log)
        assertEquals(listOf(0L, 1L), observer.result.value.pages)
        observer.unsubscribe()
    }

    @Test
    fun W5_03_hydratedPausedMutationsResumeWithTheDefaultsFunction() = runTest {
        val online = OnlineManager(initiallyOnline = false)
        val source = testClient(online = online)
        val key = queryKeyOf("add")
        repeat(2) { i ->
            source.mutation(MutationOptions<String, String, Unit>(mutationKey = key, scope = "todos") { it }).mutate("todo$i")
        }
        runCurrent()
        val snapshot = codec.decode(codec.encode(dehydrate(source)))
        assertEquals(2, snapshot.mutations.size)

        val client = testClient()
        val log = mutableListOf<String>()
        client.setMutationDefaults(
            key,
            MutationOptions<String, String, Unit> { vars -> log += "start $vars"; delay(10); log += "end $vars"; "saved $vars" },
        )
        hydrate(client, snapshot)
        client.resumePausedMutations()
        runCurrent()
        assertEquals(listOf("start todo0"), log) // one scope: one at a time, in order
        advance(20)
        assertEquals(listOf("start todo0", "end todo0", "start todo1", "end todo1"), log)
        assertEquals(listOf("saved todo0", "saved todo1"), client.mutationCache.getAll().map { it.state.value.data })
    }

    @Test
    fun W5_04_persisterWrapsTheQueryFunctionAndDefaultsToOfflineFirst() = runTest {
        val storage = mutableMapOf<String, String>()
        val persister: QueryPersister<String> = { queryFn, context, query ->
            storage[query.queryHash] ?: queryFn(context).also { storage[query.queryHash] = it }
        }
        val online = OnlineManager()
        val client = testClient(online = online)
        var calls = 0
        val key = queryKeyOf("stored")
        assertEquals("server", client.fetchQuery(QueryOptions(key, persister = persister) { calls++; "server" }))
        client.removeQueries()
        online.setOnline(false)
        // offlineFirst: the first attempt runs offline, so the stored data is read.
        val observer = QueryObserver(client, QueryOptions(key, persister = persister) { calls++; "server" })
        observer.subscribe()
        runCurrent()
        assertEquals("server", observer.result.value.data)
        assertEquals(1, calls)
        observer.unsubscribe()
        val resolved = client.find(key)!!.options
        assertEquals(NetworkMode.OfflineFirst, resolved.networkMode)
    }

    @Test
    fun W5_05_observersWaitWhileTheCacheIsRestored() = runTest {
        val client = testClient()
        val fresh = QueryOptions(queryKeyOf("fresh"), staleTime = StaleTime(1.minutes)) { "fetched" }
        val stale = QueryOptions(queryKeyOf("stale")) { "fetched" }
        val snapshot = DehydratedState(
            queries = listOf(
                DehydratedQuery(queryKeyOf("fresh"), hashQueryKey(queryKeyOf("fresh")), QueryState("restored", TestClock.START, 1, status = QueryStatus.Success)),
                DehydratedQuery(queryKeyOf("stale"), hashQueryKey(queryKeyOf("stale")), QueryState("restored", TestClock.START, 1, status = QueryStatus.Success)),
            ),
        )
        val freshObserver = QueryObserver(client, fresh)
        val staleObserver = QueryObserver(client, stale)
        val restore = async {
            client.restoring {
                assertTrue(client.isRestoring.value)
                freshObserver.subscribe()
                staleObserver.subscribe()
                assertEquals(FetchStatus.Idle, freshObserver.getCurrentResult().fetchStatus)
                assertEquals(FetchStatus.Idle, staleObserver.getCurrentResult().fetchStatus)
                client.focusManager.setFocused(false)
                client.focusManager.setFocused(true) // no refetch on focus while restoring
                delay(5)
                hydrate(client, snapshot)
            }
        }
        advance(5)
        restore.await()
        assertFalse(client.isRestoring.value)
        // When restoring ends the mount rule runs on the restored data: fresh data stays, stale data refetches.
        assertEquals(FetchStatus.Idle, freshObserver.getCurrentResult().fetchStatus)
        assertEquals("restored", freshObserver.getCurrentResult().data)
        runCurrent()
        assertEquals("fetched", staleObserver.getCurrentResult().data)
        freshObserver.unsubscribe()
        staleObserver.unsubscribe()
    }

    @Test
    fun W5_06_persistQueryClientSavesThrottledAndRestores() = runTest {
        val persister = InMemoryPersister(codec)
        val client = testClient()
        val handle = persistQueryClient(client, persister, buster = "v1")
        assertFalse(handle.restored.await()) // nothing stored yet
        client.setQueryData<String>(queryKeyOf("a")) { "1" }
        client.setQueryData<String>(queryKeyOf("b")) { "2" }
        advance(999)
        assertEquals(0, persister.persistCount)
        advance(1)
        assertEquals(1, persister.persistCount) // two changes, one save
        client.setQueryData<String>(queryKeyOf("a")) { "3" }
        advance(1000)
        assertEquals(2, persister.persistCount)
        handle.unsubscribe()
        client.setQueryData<String>(queryKeyOf("a")) { "4" }
        advance(1000)
        assertEquals(2, persister.persistCount)

        // A new client restores the snapshot; an observer created at once waits for it and does not fetch.
        val restored = testClient()
        var calls = 0
        val restoredHandle = persistQueryClient(restored, persister, buster = "v1")
        assertTrue(restored.isRestoring.value)
        val observer = QueryObserver(restored, QueryOptions(queryKeyOf("a"), staleTime = StaleTime(1.hours)) { calls++; "fetched" })
        observer.subscribe()
        assertTrue(restoredHandle.restored.await())
        assertFalse(restored.isRestoring.value)
        runCurrent()
        assertEquals("3", observer.getCurrentResult().data)
        assertEquals(0, calls)
        assertEquals("2", restored.getQueryData<String>(queryKeyOf("b")))
        observer.unsubscribe()
        restoredHandle.unsubscribe()
    }

    @Test
    fun W5_06_oldOrBustedSnapshotsAreDiscarded() = runTest {
        val persister = InMemoryPersister()
        val client = testClient()
        client.setQueryData<String>(queryKeyOf("a")) { "1" }
        persistQueryClientSave(client, persister, buster = "v1")

        assertFalse(persistQueryClientRestore(testClient(), persister, buster = "v2"))
        assertNull(persister.restore()) // removed

        persistQueryClientSave(client, persister, buster = "v1")
        advance(2.hours.inWholeMilliseconds)
        assertFalse(persistQueryClientRestore(testClient(), persister, maxAge = 1.hours, buster = "v1"))
        assertNull(persister.restore())

        client.setQueryData<String>(queryKeyOf("a")) { "1" } // collected meanwhile (gcTime 5 min)
        persistQueryClientSave(client, persister, buster = "v1")
        val fresh = testClient()
        assertTrue(persistQueryClientRestore(fresh, persister, maxAge = 1.hours, buster = "v1"))
        assertEquals("1", fresh.getQueryData<String>(queryKeyOf("a")))
    }

    @Test
    fun W5_06_aDamagedSnapshotIsRemovedAndReported() = runTest {
        val failing = object : DehydratedStateCodec {
            override fun encode(state: DehydratedState) = "not json"
            override fun decode(text: String): DehydratedState = codec.decode(text)
        }
        val persister = InMemoryPersister(failing)
        val client = testClient()
        client.setQueryData<String>(queryKeyOf("a")) { "1" }
        persistQueryClientSave(client, persister)
        val errors = mutableListOf<Throwable>()
        val target = testClient(errorHandler = { errors += it })
        val handle = persistQueryClient(target, persister)
        assertFailsWith<IllegalArgumentException> { handle.restored.await() }
        assertFalse(target.isRestoring.value)
        assertEquals(1, errors.size)
        assertNull(persister.restore()) // the damaged snapshot is gone
        handle.unsubscribe()
    }

    @Test
    fun W5_06_filePersisterRoundTripsThroughTheCodec() = runTest {
        val dir = Files.createTempDirectory("tqn-persist").toFile()
        try {
            val file = File(dir, "cache/query-cache.json")
            val persister = FilePersister(file, codec, UnconfinedTestDispatcher(testScheduler))
            assertNull(persister.restore())
            val client = testClient()
            client.setQueryData<Map<String, Any?>>(queryKeyOf("todo", 1)) { mapOf("title" to "Buy milk", "done" to false) }
            persistQueryClientSave(client, persister, buster = "multi\nline buster")
            assertTrue(file.exists())
            val restored = persister.restore()
            assertNotNull(restored)
            assertEquals("multi\nline buster", restored.buster)
            assertEquals(client.clock.now(), restored.timestamp)
            val target = testClient()
            assertTrue(persistQueryClientRestore(target, persister, buster = "multi\nline buster"))
            assertEquals(mapOf("title" to "Buy milk", "done" to false), target.getQueryData<Map<String, Any?>>(queryKeyOf("todo", 1)))
            persister.remove()
            assertFalse(file.exists())
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun W5_06_jsonCodecMapsAppTypesAndKeepsErrorsAsMessages() = runTest {
        data class Todo(val id: Long, val title: String)
        val todoCodec = JsonDehydratedStateCodec(
            encodeValue = { value, _ -> if (value is Todo) mapOf("id" to value.id, "title" to value.title) else value },
            decodeValue = { value, key ->
                if (key?.parts?.first() == "todo" && value is Map<*, *>) Todo(value["id"] as Long, value["title"] as String) else value
            },
        )
        val client = testClient(defaults = DefaultOptions(dehydrate = DehydrateOptions(shouldDehydrateQuery = { true })))
        client.setQueryData<Todo>(queryKeyOf("todo", 7)) { Todo(7, "a \"quoted\" title") }
        client.prefetchQuery(QueryOptions<String>(queryKeyOf("broken"), retry = RetryPolicy.Never) { throw Boom("down") })
        client.setQueryData<Double>(queryKeyOf("pi")) { 3.0 }
        val text = todoCodec.encode(dehydrate(client))
        val target = testClient()
        hydrate(target, todoCodec.decode(text))
        assertEquals(Todo(7, "a \"quoted\" title"), target.getQueryData<Todo>(queryKeyOf("todo", 7)))
        assertEquals(3.0, target.getQueryData<Double>(queryKeyOf("pi")))
        val error = target.queryState(queryKeyOf("broken"))?.error
        assertIs<RestoredError>(error)
        assertEquals("down", error.message)
        assertFailsWith<IllegalArgumentException> { JsonDehydratedStateCodec().encode(dehydrate(client)) } // Todo is not JSON-like
    }

    @Test
    fun W5_03_restoredMutationWaitsOfflineAndRunsOnReconnect() = runTest {
        // resume() while offline leaves the restored mutation paused; it runs when the network is back.
        val online = OnlineManager(initiallyOnline = false)
        val source = testClient(online = online)
        source.mutation(MutationOptions<String, String, Unit>(mutationKey = queryKeyOf("k")) { it }).mutate("v")
        runCurrent()
        val client = testClient(online = online)
        client.setMutationDefaults(queryKeyOf("k"), MutationOptions<String, String, Unit> { "done $it" })
        hydrate(client, dehydrate(source))
        val waiter = launch { assertEquals("done v", client.mutationCache.getAll().single().resume()) }
        runCurrent()
        assertTrue(waiter.isActive) // offline: paused, waiting for the network
        online.setOnline(true)
        runCurrent()
        assertFalse(waiter.isActive)
        assertEquals(MutationStatus.Success, client.mutationCache.getAll().single().state.value.status)
    }
}

package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Ports of the TanStack rows outside `hydration.test.tsx` that only Wave 5 unblocked (commit 40991b1): restored
 * mutations, the `persister` option and `isRestoring`.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class TqWave5RowsTest {

    @Test
    fun TQ_mutation_5_restoredMutationResumesWithoutOnMutate() = runTest {
        val client = testClient()
        val key = queryKeyOf("todos")
        val calls = mutableListOf<String>()
        client.setMutationDefaults(
            key,
            MutationOptions<String, String, String>(
                onMutate = { calls += "onMutate"; "x" },
                onSuccess = { data, vars, context -> calls += "onSuccess $data $vars $context ${this.client === client} $meta $mutationKey" },
                onSettled = { data, error, vars, context -> calls += "onSettled $data $error $vars $context" },
            ) { text -> delay(10); text },
        )
        val err = Boom("err")
        val restored = MutationState<String, String, String>(
            status = MutationStatus.Pending,
            context = "todo",
            failureCount = 1,
            failureReason = err,
            isPaused = true,
            variables = "todo",
            submittedAt = 1,
        )
        val mutation = client.mutationCache.build(MutationOptions<String, String, String>(mutationKey = key), restored)
        assertEquals(restored, mutation.state.value)

        client.resumePausedMutations()
        assertEquals(restored.copy(isPaused = false), mutation.state.value)

        advance(10)
        assertEquals(
            restored.copy(status = MutationStatus.Success, data = "todo", failureCount = 0, failureReason = null, isPaused = false),
            mutation.state.value,
        )
        assertEquals(listOf("onSuccess todo todo todo true null $key", "onSettled todo null todo todo"), calls)
    }

    @Test
    fun TQ_mutation_34_restoredPausedMutationContinues() = runTest {
        val client = testClient()
        var calls = 0
        val mutation = client.mutationCache.build(
            MutationOptions<String, Unit?, Unit> { calls++; delay(10); "data" },
            MutationState(status = MutationStatus.Pending, isPaused = true, submittedAt = client.clock.now()),
        )
        val continued = async { mutation.resume() }
        advance(10)
        assertEquals("data", continued.await())
        assertEquals(1, calls)
        assertEquals(MutationStatus.Success, mutation.state.value.status)
    }

    @Test
    fun TQ_query_15_resetOfAHydratedQueryClearsItsData() = runTest {
        val key = queryKeyOf("q15")
        val client = testClient()
        client.fetchQuery(QueryOptions(key) { "string" })
        val hydrationClient = testClient()
        hydrate(hydrationClient, dehydrate(client))
        assertEquals("string", hydrationClient.getQueryData<String>(key))
        hydrationClient.queryCache.find(QueryFilters(queryKey = key))!!.reset()
        assertNull(hydrationClient.getQueryData<String>(key))
    }

    @Test
    fun TQ_query_49_persisterReplacesTheQueryFunctionResult() = runTest {
        val key = queryKeyOf("q49")
        val client = testClient()
        client.fetchQuery(QueryOptions(key, persister = { _, _, _ -> "persisted data" }) { "data" })
        assertEquals("persisted data", client.queryCache.find(QueryFilters(queryKey = key))!!.state.value.data)
    }

    @Test
    fun TQ_queryClient_11_persisterDefaultsNetworkModeToOfflineFirst() = runTest {
        val client = testClient(defaults = DefaultOptions(queries = QueryDefaults(persister = { _, _, _ -> "ignore" })))
        assertEquals(NetworkMode.OfflineFirst, client.defaultQueryOptions(QueryOptions<Any>(queryKeyOf("q11"))).networkMode)
    }

    @Test
    fun TQ_queryClient_13_explicitNetworkModeWinsOverThePersisterDefault() = runTest {
        val client = testClient(
            defaults = DefaultOptions(queries = QueryDefaults(persister = { _, _, _ -> "ignore" }, networkMode = NetworkMode.Always)),
        )
        assertEquals(NetworkMode.Always, client.defaultQueryOptions(QueryOptions<Any>(queryKeyOf("q13"))).networkMode)
    }

    @Test
    fun TQ_queryClient_155_restoredMutationResumesWhenComingOnline() = runTest {
        // DIFFERS: Kotlin mutation defaults have no mutationFn, so the function comes from setMutationDefaults by key.
        val key = queryKeyOf("m155")
        val online = OnlineManager(initiallyOnline = false)
        val client = testClient(online = online)
        val observer = client.mutation(MutationOptions<Long, Unit, Unit>(mutationKey = key) { 1L })
        observer.mutate(Unit)
        runCurrent()
        assertTrue(observer.state.value.isPaused)
        val state = dehydrate(client)

        val newClient = testClient(online = online)
        newClient.setMutationDefaults(key, MutationOptions<Long, Unit, Unit> { 1L })
        hydrate(newClient, state)
        assertTrue(newClient.mutationCache.getAll()[0].state.value.isPaused) // still offline
        newClient.resumePausedMutations()
        runCurrent()
        assertTrue(newClient.mutationCache.getAll()[0].state.value.isPaused)

        online.setOnline(true)
        runCurrent()
        assertEquals(MutationStatus.Success, newClient.mutationCache.getAll()[0].state.value.status)
    }

    @Test
    fun TQ_infiniteQueryBehavior_10_persisterRunsOncePerInfiniteFetch() = runTest {
        val client = testClient()
        var persisterCalls = 0
        val observer = InfiniteQueryObserver(
            client,
            InfiniteQueryOptions<Int, Int>(
                queryKey = queryKeyOf("ib10"),
                initialPageParam = 1,
                getNextPageParam = { last, _, _, _ -> last + 1 },
                persister = { fn, ctx, _ -> persisterCalls++; fn(ctx) },
            ) { it.pageParam },
        )
        observer.subscribe()
        runCurrent()
        assertEquals(1, persisterCalls)
        assertEquals(listOf(1), observer.result.value.pages)
        observer.unsubscribe()
    }

    @Test
    fun TQ_queryObserver_73_optimisticResultIsIdleWhileRestoring() = runTest {
        val client = testClient()
        val options = QueryOptions(queryKeyOf("qo73")) { "data" }
        val observer = QueryObserver(client, options)
        client.beginRestoring()
        assertEquals(FetchStatus.Idle, observer.getOptimisticResult(options).fetchStatus)
        assertEquals(FetchStatus.Idle, observer.getCurrentResult().fetchStatus)
        client.endRestoring()
        assertEquals(FetchStatus.Fetching, observer.getOptimisticResult(options).fetchStatus)
    }
}

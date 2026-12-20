package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNotSame
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds

/**
 * Ports of TanStack `hydration.test.tsx` (commit 40991b1). TanStack's `JSON.stringify`/`JSON.parse` round trip is
 * [JsonDehydratedStateCodec] here.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class TqHydrationTest {

    private val codec = JsonDehydratedStateCodec()

    private fun roundTrip(state: DehydratedState): DehydratedState = codec.decode(codec.encode(state))

    private suspend fun TestScope.prefetch(client: QueryClient, key: QueryKey, value: Any, latency: Long = 0, gcTime: Long? = null) {
        val job = launch {
            client.prefetchQuery(QueryOptions(key, gcTime = gcTime?.milliseconds) { delay(latency); value })
        }
        advance(latency)
        job.join()
    }

    private fun QueryClient.find(key: QueryKey): Query<*>? = queryCache.find(QueryFilters(queryKey = key))

    private data class Page(val items: List<String>, val next: Int)

    private fun pagedOptions(key: QueryKey, pages: Int? = null) = InfiniteQueryOptions<Page, Int>(
        queryKey = key,
        initialPageParam = 0,
        getNextPageParam = { last, _, _, _ -> last.next },
        pages = pages,
    ) { ctx -> delay(10); Page(listOf("item-${ctx.pageParam}"), ctx.pageParam + 1) }

    @Test
    fun TQ_hydration_1_dehydrateQueryCopiesTheStateWithATimestamp() = runTest {
        val client = testClient()
        val key = queryKeyOf("h1")
        client.setQueryData<String>(key) { "data" }
        val query = client.find(key)!!
        advance(5)
        val dehydrated = dehydrateQuery(query)
        assertEquals(query.queryHash, dehydrated.queryHash)
        assertEquals(key, dehydrated.queryKey)
        assertEquals(query.state.value, dehydrated.state)
        assertNotSame<Any>(query.state.value, dehydrated.state)
        assertEquals(TestClock.START + 5, dehydrated.dehydratedAt)
    }

    @Test
    fun TQ_hydration_2_dehydrateQuerySerializesTheData() = runTest {
        val client = testClient()
        val key = queryKeyOf("h2")
        val data = Instant.parse("2024-01-01T00:00:00Z")
        client.setQueryData<Instant>(key) { data }
        val seen = mutableListOf<Any>()
        val dehydrated = dehydrateQuery(client.find(key)!!) { seen += it; it.toString() }
        assertEquals("2024-01-01T00:00:00Z", dehydrated.state.data)
        assertEquals(listOf<Any>(data), seen)
        assertSame(data, client.find(key)!!.state.value.data)
    }

    @Test
    fun TQ_hydration_4_serializableValuesSurviveARoundTrip() = runTest {
        // Kotlin data is never null, so TanStack's `null` value has no counterpart.
        val values = mapOf(
            queryKeyOf("string") to "string",
            queryKeyOf("number") to 1L,
            queryKeyOf("boolean") to true,
            queryKeyOf("array") to listOf("string", 0L),
            queryKeyOf("nested") to mapOf("key" to listOf(mapOf("nestedKey" to 1L))),
        )
        val client = testClient()
        values.forEach { (key, value) -> prefetch(client, key, value) }
        val parsed = roundTrip(dehydrate(client))
        val hydrationClient = testClient()
        hydrate(hydrationClient, parsed)
        values.forEach { (key, value) -> assertEquals(value, hydrationClient.find(key)?.state?.value?.data) }
        var calls = 0
        values.forEach { (key, _) ->
            hydrationClient.fetchQuery(QueryOptions<Any>(key, staleTime = StaleTime(1000.milliseconds)) { calls++; "fetched" })
        }
        assertEquals(0, calls)
    }

    @Test
    fun TQ_hydration_5_shouldDehydrateQueryFalseLeavesQueriesOut() = runTest {
        val client = testClient()
        prefetch(client, queryKeyOf("h5"), "string")
        assertTrue(dehydrate(client, DehydrateOptions(shouldDehydrateQuery = { false })).queries.isEmpty())
    }

    @Test
    fun TQ_hydration_6_hydratedQueryUsesTheGcTimeOfTheNewClient() = runTest {
        val client = testClient()
        val key = queryKeyOf("h6")
        prefetch(client, key, "string", gcTime = 50)
        val parsed = roundTrip(dehydrate(client))
        advance(20)
        val hydrationClient = testClient()
        hydrate(hydrationClient, parsed)
        assertEquals("string", hydrationClient.find(key)?.state?.value?.data)
        advance(100)
        assertEquals("string", hydrationClient.find(key)?.state?.value?.data)
    }

    @Test
    fun TQ_hydration_7_hydrateDefaultOptionsReachHydratedQueries() = runTest {
        val client = testClient()
        val key = queryKeyOf("h7")
        prefetch(client, key, "string")
        val retry = RetryPolicy.times(10)
        val hydrationClient = testClient()
        hydrate(hydrationClient, roundTrip(dehydrate(client)), HydrateOptions(queries = QueryDefaults(retry = retry)))
        assertSame(retry, hydrationClient.find(key)!!.options.retry)
    }

    @Test
    fun TQ_hydration_8_clientDehydrateAndHydrateDefaultsAreUsed() = runTest {
        val key = queryKeyOf("h8")
        val client = testClient(defaults = DefaultOptions(dehydrate = DehydrateOptions(shouldDehydrateQuery = { true })))
        client.prefetchQuery(QueryOptions<String>(key, retry = RetryPolicy.Never) { throw Boom("error") })
        val dehydrated = dehydrate(client)
        assertEquals(1, dehydrated.queries.size)
        assertEquals("error", dehydrated.queries[0].state.error?.message)
        val retry = RetryPolicy.times(10)
        val hydrationClient = testClient(defaults = DefaultOptions(hydrate = HydrateOptions(queries = QueryDefaults(retry = retry))))
        hydrate(hydrationClient, roundTrip(dehydrated), HydrateOptions(queries = QueryDefaults(gcTime = 10.milliseconds)))
        val query = hydrationClient.find(key)!!
        assertSame(retry, query.options.retry)
        assertEquals(10.milliseconds, query.options.gcTime)
        assertEquals("error", query.state.value.error?.message)
    }

    @Test
    fun TQ_hydration_9_clientMutationDehydrateAndHydrateDefaultsAreUsed() = runTest {
        val key = queryKeyOf("h9")
        val client = testClient(
            defaults = DefaultOptions(dehydrate = DehydrateOptions(shouldDehydrateMutation = { it.state.value.data == "done" })),
        )
        client.mutationCache.build(MutationOptions<String, Unit, Unit>(mutationKey = key) { "done" }).execute(Unit)
        val dehydrated = dehydrate(client)
        assertEquals(1, dehydrated.mutations.size)
        assertEquals("done", dehydrated.mutations[0].state.data)
        val retry = RetryPolicy.times(10)
        val hydrationClient = testClient(
            defaults = DefaultOptions(hydrate = HydrateOptions(mutations = MutationDefaults(retry = retry))),
        )
        hydrate(hydrationClient, roundTrip(dehydrated), HydrateOptions(mutations = MutationDefaults(gcTime = 10.milliseconds)))
        val mutation = hydrationClient.mutationCache.find(MutationFilters(mutationKey = key))!!
        assertSame(retry, mutation.options.retry)
        assertEquals(10.milliseconds, mutation.options.gcTime)
    }

    @Test
    fun TQ_hydration_10_complexKeysSurviveARoundTrip() = runTest {
        val key = queryKeyOf("h10", mapOf("key" to listOf("string"), "key2" to 0))
        val client = testClient()
        prefetch(client, key, "string")
        val hydrationClient = testClient()
        hydrate(hydrationClient, roundTrip(dehydrate(client)))
        assertEquals("string", hydrationClient.find(key)?.state?.value?.data)
        var calls = 0
        hydrationClient.fetchQuery(QueryOptions<Any>(key, staleTime = StaleTime(100.milliseconds)) { calls++; "x" })
        assertEquals(0, calls)
    }

    @Test
    fun TQ_hydration_11_onlySuccessfulQueriesAreDehydratedByDefault() = runTest {
        val client = testClient()
        prefetch(client, queryKeyOf("success"), "success")
        val loading = launch { client.prefetchQuery(QueryOptions(queryKeyOf("loading")) { delay(10_000); "loading" }) }
        client.prefetchQuery(QueryOptions<String>(queryKeyOf("error"), retry = RetryPolicy.Never) { throw Boom() })
        runCurrent()
        val hydrationClient = testClient()
        hydrate(hydrationClient, roundTrip(dehydrate(client)))
        assertEquals("success", hydrationClient.find(queryKeyOf("success"))?.state?.value?.data)
        assertNull(hydrationClient.find(queryKeyOf("loading")))
        assertNull(hydrationClient.find(queryKeyOf("error")))
        loading.cancel()
    }

    @Test
    fun TQ_hydration_12_shouldDehydrateQueryFiltersQueries() = runTest {
        val client = testClient()
        prefetch(client, queryKeyOf("string"), "string")
        prefetch(client, queryKeyOf("number"), 1L)
        val dehydrated = dehydrate(client, DehydrateOptions(shouldDehydrateQuery = { it.queryKey != queryKeyOf("string") }))
        assertNull(dehydrated.queries.find { it.queryKey == queryKeyOf("string") })
        val hydrationClient = testClient()
        hydrate(hydrationClient, roundTrip(dehydrated))
        assertNull(hydrationClient.find(queryKeyOf("string")))
        assertEquals(1L, hydrationClient.find(queryKeyOf("number"))?.state?.value?.data)
    }

    @Test
    fun TQ_hydration_13_olderHydratedDataDoesNotOverwriteTheCache() = runTest {
        val key = queryKeyOf("h13")
        val client = testClient()
        prefetch(client, key, "string-older", latency = 5)
        val parsed = roundTrip(dehydrate(client))
        val hydrationClient = testClient()
        prefetch(hydrationClient, key, "string-newer", latency = 5)
        hydrate(hydrationClient, parsed)
        assertEquals("string-newer", hydrationClient.find(key)?.state?.value?.data)
    }

    @Test
    fun TQ_hydration_14_newerHydratedDataOverwritesTheCache() = runTest {
        val key = queryKeyOf("h14")
        val hydrationClient = testClient()
        prefetch(hydrationClient, key, "string-older", latency = 5)
        val client = testClient()
        prefetch(client, key, "string-newer", latency = 5)
        hydrate(hydrationClient, roundTrip(dehydrate(client)))
        assertEquals("string-newer", hydrationClient.find(key)?.state?.value?.data)
    }

    @Test
    fun TQ_hydration_15_pausedMutationIsDehydratedAndContinuesAfterHydration() = runTest {
        val key = queryKeyOf("addTodo")
        val online = OnlineManager(initiallyOnline = false)
        val serverClient = testClient(online = online)
        serverClient.setMutationDefaults(
            key,
            MutationOptions<Map<String, Any?>, Map<String, Any?>, Map<String, Any?>>(
                onMutate = { vars -> mapOf("optimisticTodo" to mapOf("id" to 1L, "text" to vars["text"])) },
                retry = RetryPolicy.times(3),
                retryDelay = RetryDelay.fixed(10.milliseconds),
            ) { throw Boom("offline") },
        )
        serverClient.mutation(MutationOptions<Map<String, Any?>, Map<String, Any?>, Map<String, Any?>>(mutationKey = key))
            .mutate(mapOf("text" to "text"))
        advance(50)
        val parsed = roundTrip(dehydrate(serverClient))
        serverClient.clear()

        val client = testClient()
        var addCalls = 0
        var onMutateCalls = 0
        val successes = mutableListOf<List<Any?>>()
        client.setMutationDefaults(
            key,
            MutationOptions<Map<String, Any?>, Map<String, Any?>, Map<String, Any?>>(
                onMutate = { onMutateCalls++; emptyMap() },
                onSuccess = { data, vars, context -> successes += listOf(data, vars, context, this.client, meta, mutationKey) },
                retry = RetryPolicy.times(3),
                retryDelay = RetryDelay.fixed(10.milliseconds),
            ) { vars -> addCalls++; mapOf("id" to 2L, "text" to vars["text"]) },
        )
        hydrate(client, parsed)
        client.resumePausedMutations()
        runCurrent()
        assertEquals(1, addCalls)
        assertEquals(0, onMutateCalls)
        assertEquals(
            listOf(
                listOf(
                    mapOf("id" to 2L, "text" to "text"),
                    mapOf("text" to "text"),
                    mapOf("optimisticTodo" to mapOf("id" to 1L, "text" to "text")),
                    client,
                    null,
                    key,
                ),
            ),
            successes,
        )
    }

    @Test
    fun TQ_hydration_16_shouldDehydrateMutationFalseLeavesMutationsOut() = runTest {
        val key = queryKeyOf("h16")
        val client = testClient()
        client.setMutationDefaults(key, MutationOptions<String, String, Unit> { throw Boom("offline") })
        client.mutation(MutationOptions<String, String, Unit>(mutationKey = key)).mutate("text")
        advance(1)
        assertTrue(dehydrate(client, DehydrateOptions(shouldDehydrateMutation = { false })).mutations.isEmpty())
    }

    @Test
    fun TQ_hydration_17_aMutationBetweenRetriesIsNotPausedSoNotDehydrated() = runTest {
        val key = queryKeyOf("h17")
        val client = testClient()
        client.setMutationDefaults(
            key,
            MutationOptions<String, String, Unit>(retry = RetryPolicy.times(1), retryDelay = RetryDelay.fixed(20.milliseconds)) {
                throw Boom("offline")
            },
        )
        client.mutation(MutationOptions<String, String, Unit>(mutationKey = key)).mutate("text")
        advance(1)
        assertTrue(dehydrate(client).mutations.isEmpty())
        advance(30)
    }

    @Test
    fun TQ_hydration_18_emptyOrMissingPartsAreAccepted() = runTest {
        val client = testClient()
        hydrate(client, DehydratedState(mutations = emptyList()))
        hydrate(client, DehydratedState())
        hydrate(client, DehydratedState(queries = emptyList()))
        hydrate(client, null)
        assertTrue(client.queryCache.getAll().isEmpty())
    }

    @Test
    fun TQ_hydration_19_aFetchingQueryIsHydratedIdle() = runTest {
        val key = queryKeyOf("h19")
        val client = testClient()
        var first = true
        client.fetchQuery(QueryOptions(key) { if (first) { first = false; "string" } else { delay(100); "string" } })
        launch { client.refetchQueries(QueryFilters(queryKey = key)) }
        runCurrent()
        val dehydrated = dehydrate(client)
        assertEquals(FetchStatus.Fetching, dehydrated.queries.single { it.queryHash == hashQueryKey(key) }.state.fetchStatus)
        val hydrationClient = testClient()
        hydrate(hydrationClient, roundTrip(dehydrated))
        assertEquals(FetchStatus.Idle, hydrationClient.find(key)?.state?.value?.fetchStatus)
        advance(100)
    }

    @Test
    fun TQ_hydration_20_queryMetaSurvivesARoundTrip() = runTest {
        val client = testClient()
        client.fetchQuery(QueryOptions(queryKeyOf("meta"), meta = mapOf("some" to "meta")) { "meta" })
        client.fetchQuery(QueryOptions(queryKeyOf("no-meta")) { "no-meta" })
        val dehydrated = dehydrate(client)
        assertEquals(mapOf("some" to "meta"), dehydrated.queries.single { it.queryKey == queryKeyOf("meta") }.meta)
        assertNull(dehydrated.queries.single { it.queryKey == queryKeyOf("no-meta") }.meta)
        val hydrationClient = testClient()
        hydrate(hydrationClient, roundTrip(dehydrated))
        assertEquals(mapOf("some" to "meta"), hydrationClient.find(queryKeyOf("meta"))?.meta)
        assertNull(hydrationClient.find(queryKeyOf("no-meta"))?.meta)
    }

    @Test
    fun TQ_hydration_21_mutationMetaSurvivesARoundTrip() = runTest {
        val client = testClient()
        client.mutationCache.build(MutationOptions<String, Unit, Unit>(mutationKey = queryKeyOf("meta"), meta = mapOf("some" to "meta")) { "meta" })
            .execute(Unit)
        client.mutationCache.build(MutationOptions<String, Unit, Unit>(mutationKey = queryKeyOf("no-meta")) { "no-meta" }).execute(Unit)
        val dehydrated = dehydrate(client, DehydrateOptions(shouldDehydrateMutation = { true }))
        assertEquals(mapOf("some" to "meta"), dehydrated.mutations[0].meta)
        assertNull(dehydrated.mutations[1].meta)
        val hydrationClient = testClient()
        hydrate(hydrationClient, roundTrip(dehydrated))
        assertEquals(mapOf("some" to "meta"), hydrationClient.mutationCache.find(MutationFilters(mutationKey = queryKeyOf("meta")))?.meta)
        assertNull(hydrationClient.mutationCache.find(MutationFilters(mutationKey = queryKeyOf("no-meta")))?.meta)
    }

    @Test
    fun TQ_hydration_22_hydratingIntoARunningQueryKeepsItsFetchStatus() = runTest {
        val key = queryKeyOf("h22")
        val options = QueryOptions(key) { delay(10); "string" }
        val client = testClient()
        prefetch(client, key, "string", latency = 10)
        val dehydrated = dehydrate(client)
        assertEquals(FetchStatus.Idle, dehydrated.queries.single().state.fetchStatus)
        val hydrationClient = testClient()
        val job = launch { hydrationClient.prefetchQuery(options) }
        runCurrent()
        hydrate(hydrationClient, roundTrip(dehydrated))
        assertEquals(FetchStatus.Fetching, hydrationClient.find(key)?.state?.value?.fetchStatus)
        advance(10)
        job.join()
        assertEquals(FetchStatus.Idle, hydrationClient.find(key)?.state?.value?.fetchStatus)
    }

    @Test
    fun TQ_hydration_23_mutationScopeSurvivesARoundTrip() = runTest {
        val key = queryKeyOf("h23")
        val client = testClient(online = OnlineManager(initiallyOnline = false))
        client.mutation(MutationOptions<String, String, Unit>(mutationKey = key, scope = "scope") { "mutation" }).mutate("vars")
        runCurrent()
        val dehydrated = dehydrate(client)
        assertEquals("scope", dehydrated.mutations[0].scope)
        val hydrationClient = testClient()
        hydrate(hydrationClient, roundTrip(dehydrated))
        assertEquals("scope", hydrationClient.mutationCache.getAll().single().options.scope)
    }

    @Test
    fun TQ_hydration_27_serializeAndDeserializeDataFromClientDefaults() = runTest {
        val key = queryKeyOf("h27")
        val client = testClient(
            defaults = DefaultOptions(
                dehydrate = DehydrateOptions(shouldDehydrateQuery = { true }, serializeData = { (it as Instant).toString() }),
            ),
        )
        client.fetchQuery(QueryOptions(key) { Instant.parse("2024-01-01T00:00:00Z") })
        val hydrationClient = testClient(
            defaults = DefaultOptions(hydrate = HydrateOptions(deserializeData = { Instant.parse(it as String) })),
        )
        hydrate(hydrationClient, dehydrate(client))
        assertIs<Instant>(hydrationClient.getQueryData<Instant>(key))
    }

    @Test
    fun TQ_hydration_28_newerHydratedDataOverwritesWithDeserializeData() = runTest {
        val key = queryKeyOf("h28")
        val hydrationClient = testClient(
            defaults = DefaultOptions(hydrate = HydrateOptions(deserializeData = { Instant.parse(it as String) })),
        )
        prefetch(hydrationClient, key, Instant.parse("2024-01-01T00:00:00Z"), latency = 5)
        val client = testClient(
            defaults = DefaultOptions(
                dehydrate = DehydrateOptions(shouldDehydrateQuery = { true }, serializeData = { (it as Instant).toString() }),
            ),
        )
        prefetch(client, key, Instant.parse("2024-01-02T00:00:00Z"), latency = 10)
        hydrate(hydrationClient, dehydrate(client))
        assertEquals(Instant.parse("2024-01-02T00:00:00Z"), hydrationClient.getQueryData<Instant>(key))
    }

    @Test
    fun TQ_hydration_36_infiniteQueryTypeIsDehydratedAndDataKept() = runTest {
        val key = queryKeyOf("h36")
        val client = testClient()
        val job = launch { client.prefetchInfiniteQuery(pagedOptions(key)) }
        advance(10)
        job.join()
        val dehydrated = dehydrate(client)
        assertEquals(QueryType.Infinite, dehydrated.queries.single().queryType)
        val hydrationClient = testClient()
        hydrate(hydrationClient, dehydrated)
        assertEquals(InfiniteData(listOf(Page(listOf("item-0"), 1)), listOf(0)), hydrationClient.find(key)?.state?.value?.data)
    }

    @Test
    fun TQ_hydration_37_hydratedInfiniteQueryFetchesPagesAgain() = runTest {
        val key = queryKeyOf("h37")
        val client = testClient()
        val job = launch { client.prefetchInfiniteQuery(pagedOptions(key)) }
        advance(10)
        job.join()
        val hydrationClient = testClient()
        hydrate(hydrationClient, dehydrate(client))
        val fetch = async { hydrationClient.fetchInfiniteQuery(pagedOptions(key)) }
        advance(10)
        val data = fetch.await()
        assertEquals(1, data.pages.size)
        assertEquals(1, data.pageParams.size)
    }

    @Test
    fun TQ_hydration_38_hydratedQueryIsInfinite() = runTest {
        val key = queryKeyOf("h38")
        val client = testClient()
        val job = launch { client.prefetchInfiniteQuery(pagedOptions(key)) }
        advance(10)
        job.join()
        val dehydrated = dehydrate(client)
        assertEquals(QueryType.Infinite, dehydrated.queries.single().queryType)
        val hydrationClient = testClient()
        hydrate(hydrationClient, dehydrated)
        assertEquals(QueryType.Infinite, hydrationClient.find(key)?.queryType)
    }

    @Test
    fun TQ_hydration_39_refetchAfterHydrationKeepsThePagesStructure() = runTest {
        val key = queryKeyOf("h39")
        val client = testClient()
        val job = launch { client.prefetchInfiniteQuery(pagedOptions(key)) }
        advance(10)
        job.join()
        val hydrationClient = testClient()
        hydrate(hydrationClient, dehydrate(client))
        val before = hydrationClient.queryData(key) as InfiniteData<*, *>
        assertEquals(1, before.pages.size)
        assertEquals(1, before.pageParams.size)
        val fetch = async { hydrationClient.fetchInfiniteQuery(pagedOptions(key)) }
        advance(10)
        assertEquals(InfiniteData(listOf(Page(listOf("item-0"), 1)), listOf(0)), fetch.await())
    }

    @Test
    fun TQ_hydration_40_plainOptionsLaterDoNotMakeItAPlainQuery() = runTest {
        val key = queryKeyOf("h40")
        val client = testClient()
        val job = launch { client.prefetchInfiniteQuery(pagedOptions(key)) }
        advance(10)
        job.join()
        val hydrationClient = testClient()
        hydrate(hydrationClient, dehydrate(client))
        val query = hydrationClient.find(key)!!
        assertEquals(QueryType.Infinite, query.queryType)
        QueryObserver(hydrationClient, QueryOptions<Any>(key)) // its options reach the query at once
        assertEquals(QueryType.Infinite, query.queryType)
    }

    @Test
    fun TQ_hydration_41_refetchAfterHydrationReloadsEveryPage() = runTest {
        val key = queryKeyOf("h41")
        val client = testClient()
        val job = launch { client.prefetchInfiniteQuery(pagedOptions(key, pages = 2)) }
        advance(20)
        job.join()
        val hydrationClient = testClient()
        hydrate(hydrationClient, dehydrate(client))
        assertEquals(2, (hydrationClient.queryData(key) as InfiniteData<*, *>).pages.size)
        val fetch = async { hydrationClient.fetchInfiniteQuery(pagedOptions(key, pages = 2)) }
        advance(20)
        assertEquals(
            InfiniteData(listOf(Page(listOf("item-0"), 1), Page(listOf("item-1"), 2)), listOf(0, 1)),
            fetch.await(),
        )
        assertNotNull(hydrationClient.find(key))
    }
}

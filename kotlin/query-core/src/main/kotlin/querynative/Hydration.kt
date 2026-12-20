package querynative

/**
 * One query in a [DehydratedState] (W5-01): its key and cache id, its state (data passed through `serializeData`),
 * its `meta`, whether it is an infinite query, and the clock time it was dehydrated.
 */
public data class DehydratedQuery(
    /** The query key. */
    val queryKey: QueryKey,
    /** The cache id ([Query.queryHash]). */
    val queryHash: String,
    /** The state at dehydration; `data` is the serialized data. */
    val state: QueryState<Any>,
    /** The query's `meta`, or null. */
    val meta: QueryMeta? = null,
    /** [QueryType.Infinite] for an infinite query: it stays infinite after hydration. */
    val queryType: QueryType = QueryType.Query,
    /** Clock time (ms) of the dehydration. */
    val dehydratedAt: Long = 0,
)

/** One mutation in a [DehydratedState] (W5-01): its key, state, `meta` and scope. */
public data class DehydratedMutation(
    /** The mutation key, or null. */
    val mutationKey: QueryKey?,
    /** The state at dehydration (variables and context included). */
    val state: MutationState<Any?, Any?, Any?>,
    /** The mutation's `meta`, or null. */
    val meta: QueryMeta? = null,
    /** The scope id, or null. */
    val scope: String? = null,
)

/** A snapshot of a client's cache made by [dehydrate] and put back by [hydrate] (W5-01, W5-02). */
public data class DehydratedState(
    /** The dehydrated queries. */
    val queries: List<DehydratedQuery> = emptyList(),
    /** The dehydrated mutations. */
    val mutations: List<DehydratedMutation> = emptyList(),
)

/**
 * Options of [dehydrate] (W5-01). Null fields fall back to the client's `defaultOptions.dehydrate`, then to the
 * defaults: only `success` queries ([defaultShouldDehydrateQuery]), only paused mutations
 * ([defaultShouldDehydrateMutation]), data kept as it is.
 */
public data class DehydrateOptions(
    /** Which queries go into the snapshot. */
    val shouldDehydrateQuery: ((Query<*>) -> Boolean)? = null,
    /** Which mutations go into the snapshot. */
    val shouldDehydrateMutation: ((Mutation<*, *, *>) -> Boolean)? = null,
    /** Turns query data into what the snapshot stores (for example a JSON-friendly value). */
    val serializeData: ((Any) -> Any)? = null,
)

/**
 * Options of [hydrate] (W5-02). Null fields fall back to the client's `defaultOptions.hydrate`; the call's fields win
 * field by field.
 */
public data class HydrateOptions(
    /** Options for queries that hydration creates (for example `retry` or `gcTime`). */
    val queries: QueryDefaults? = null,
    /** Options for the mutations that hydration creates. */
    val mutations: MutationDefaults? = null,
    /** Turns stored data back into the app's data (the reverse of `serializeData`). */
    val deserializeData: ((Any) -> Any)? = null,
)

/** The default query filter of [dehydrate]: only queries in `success`. */
public fun defaultShouldDehydrateQuery(query: Query<*>): Boolean = query.state.value.status == QueryStatus.Success

/** The default mutation filter of [dehydrate]: only paused mutations (they can run again after a restart). */
public fun defaultShouldDehydrateMutation(mutation: Mutation<*, *, *>): Boolean = mutation.state.value.isPaused

/**
 * One query as it goes into a snapshot (W5-01, TanStack `dehydrateQuery`): a copy of its state with the data passed
 * through [serializeData]. The query itself is not changed.
 */
public fun dehydrateQuery(query: Query<*>, serializeData: ((Any) -> Any)? = null): DehydratedQuery {
    val state = query.state.value
    val data = state.data?.let { serializeData?.invoke(it) ?: it }
    return DehydratedQuery(
        queryKey = query.queryKey,
        queryHash = query.queryHash,
        state = QueryState(
            data = data,
            dataUpdatedAt = state.dataUpdatedAt,
            dataUpdateCount = state.dataUpdateCount,
            error = state.error,
            errorUpdatedAt = state.errorUpdatedAt,
            errorUpdateCount = state.errorUpdateCount,
            failureCount = state.failureCount,
            failureReason = state.failureReason,
            status = state.status,
            fetchStatus = state.fetchStatus,
            isInvalidated = state.isInvalidated,
            fetchDirection = state.fetchDirection,
        ),
        meta = query.meta,
        queryType = query.queryType,
        dehydratedAt = query.client.clock.now(),
    )
}

/** One mutation as it goes into a snapshot (W5-01). */
public fun dehydrateMutation(mutation: Mutation<*, *, *>): DehydratedMutation = DehydratedMutation(
    mutationKey = mutation.mutationKey,
    state = mutation.state.value,
    meta = mutation.meta,
    scope = mutation.scopeId,
)

/**
 * A snapshot of [client]'s cache (W5-01): by default its `success` queries and its paused mutations. Turn it into text
 * with a [DehydratedStateCodec] to store it, and put it back with [hydrate].
 * `val snapshot = dehydrate(client, DehydrateOptions(shouldDehydrateQuery = { it.queryKey.parts.first() == "todos" }))`.
 */
public fun dehydrate(client: QueryClient, options: DehydrateOptions? = null): DehydratedState {
    val defaults = client.defaultOptions.dehydrate
    val shouldQuery = options?.shouldDehydrateQuery ?: defaults.shouldDehydrateQuery ?: ::defaultShouldDehydrateQuery
    val shouldMutation = options?.shouldDehydrateMutation ?: defaults.shouldDehydrateMutation ?: ::defaultShouldDehydrateMutation
    val serializeData = options?.serializeData ?: defaults.serializeData
    return DehydratedState(
        queries = client.queryCache.getAll().filter(shouldQuery).map { dehydrateQuery(it, serializeData) },
        mutations = client.mutationCache.getAll().filter(shouldMutation).map(::dehydrateMutation),
    )
}

/**
 * Puts a snapshot into [client]'s cache (W5-02). A missing query is created `idle` (a fetch that ran at dehydration
 * is not restored) with the hydrate options. An existing query takes the snapshot's state only when the snapshot's
 * data is newer (`dataUpdatedAt`), and keeps its own fetch status. An infinite query stays infinite. Mutations are
 * added; paused ones run with [QueryClient.resumePausedMutations] (W5-03). A null [state] is ignored.
 * `hydrate(client, snapshot, HydrateOptions(queries = QueryDefaults(gcTime = 1.hours)))`.
 */
@Suppress("UNCHECKED_CAST")
public fun hydrate(client: QueryClient, state: DehydratedState?, options: HydrateOptions? = null) {
    if (state == null) return
    val defaults = client.defaultOptions.hydrate
    val queryDefaults = (defaults.queries ?: QueryDefaults()).mergedWith(options?.queries ?: QueryDefaults())
    val mutationDefaults = (defaults.mutations ?: MutationDefaults()).mergedWith(options?.mutations ?: MutationDefaults())
    val deserializeData = options?.deserializeData ?: defaults.deserializeData
    client.notifyManager.batch {
        state.mutations.forEach { dehydrated ->
            val mutationOptions = MutationOptions<Any?, Any?, Any?>(
                mutationKey = dehydrated.mutationKey,
                retry = mutationDefaults.retry,
                retryDelay = mutationDefaults.retryDelay,
                networkMode = mutationDefaults.networkMode,
                scope = dehydrated.scope,
                gcTime = mutationDefaults.gcTime,
                meta = dehydrated.meta,
            )
            client.mutationCache.build(mutationOptions, dehydrated.state)
        }
        state.queries.forEach { dehydrated ->
            val data = dehydrated.state.data?.let { deserializeData?.invoke(it) ?: it }
            val hydrated = dehydrated.state.copy(data = data)
            val existing = client.queryCache.get(dehydrated.queryHash) as Query<Any>?
            if (existing != null) {
                existing.hydrate(hydrated)
            } else {
                val queryOptions = queryDefaults.applyTo(
                    QueryOptions<Any>(dehydrated.queryKey, queryHash = dehydrated.queryHash, meta = dehydrated.meta),
                )
                client.queryCache.buildResolved(
                    client.resolve(queryOptions),
                    initialState = hydrated.copy(
                        fetchStatus = FetchStatus.Idle,
                        status = if (data != null) QueryStatus.Success else hydrated.status,
                    ),
                    infinite = dehydrated.queryType == QueryType.Infinite,
                )
            }
        }
    }
}

/** These defaults overridden by every non-null field of [other]. */
internal fun MutationDefaults.mergedWith(other: MutationDefaults): MutationDefaults = MutationDefaults(
    retry = other.retry ?: retry,
    retryDelay = other.retryDelay ?: retryDelay,
    networkMode = other.networkMode ?: networkMode,
    gcTime = other.gcTime ?: gcTime,
)

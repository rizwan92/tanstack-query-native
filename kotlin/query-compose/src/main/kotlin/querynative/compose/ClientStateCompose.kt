package querynative.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch
import querynative.InfiniteQueryOptions
import querynative.Mutation
import querynative.MutationFilters
import querynative.MutationState
import querynative.QueryClient
import querynative.QueryFilters
import querynative.QueryOptions

/**
 * The number of matching queries that are fetching, kept up to date (TanStack `useIsFetching`, B32). Filters are
 * compared by equality: remember a filter that holds a `predicate` lambda, or it is re-subscribed on every frame.
 */
@Composable
public fun rememberIsFetching(
    filters: QueryFilters = QueryFilters(),
    client: QueryClient = LocalQueryClient.current,
): State<Int> {
    val flow = remember(client, filters) { client.watchIsFetching(filters) }
    return flow.collectAsStateWithLifecycle(initialValue = client.isFetching(filters))
}

/** The number of matching mutations that are pending (TanStack `useIsMutating`, B32); filters as in [rememberIsFetching]. */
@Composable
public fun rememberIsMutating(
    filters: MutationFilters = MutationFilters(),
    client: QueryClient = LocalQueryClient.current,
): State<Int> {
    val flow = remember(client, filters) { client.watchIsMutating(filters) }
    return flow.collectAsStateWithLifecycle(initialValue = client.isMutating(filters))
}

/**
 * [select] applied to every mutation matching [filters], in creation order, kept up to date (TanStack
 * `useMutationState`, W3-06). It is read again on every frame with the newest [select]; an equal list keeps its instance.
 */
@Composable
public fun <R> rememberMutationState(
    filters: MutationFilters = MutationFilters(),
    client: QueryClient = LocalQueryClient.current,
    select: (Mutation<*, *, *>) -> R,
): State<List<R>> {
    // The flow only signals changes; like TanStack, the list is read again on every frame (a new select or a silent
    // change is seen) and an equal list keeps its previous instance.
    val changes = remember(client, filters) { client.watchMutationState(filters) { it.state.value } }
    changes.collectAsStateWithLifecycle(initialValue = emptyList()).value
    val next = client.mutationState(filters, select)
    val held = remember { Held<List<R>>() }
    val shown = held.value?.takeIf { it == next } ?: next.also { held.value = it }
    return rememberUpdatedState(shown)
}

/** [rememberMutationState] returning each mutation's state. */
@Composable
public fun rememberMutationState(
    filters: MutationFilters = MutationFilters(),
    client: QueryClient = LocalQueryClient.current,
): State<List<MutationState<*, *, *>>> = rememberMutationState(filters, client) { it.state.value }

/**
 * Starts [QueryClient.prefetchQuery] when the key first appears in composition and the cache has no query for it
 * (TanStack `usePrefetchQuery`). It never throws and returns nothing; children read the data with [rememberQuery].
 * The fetch starts before this function returns, so children composed in the same frame join it.
 */
@Composable
public fun <T : Any> PrefetchQuery(
    options: QueryOptions<T>,
    client: QueryClient = LocalQueryClient.current,
) {
    remember(client, options.queryKey) {
        if (client.queryState(options.queryKey) != null) return@remember null
        client.scope.launch(start = CoroutineStart.UNDISPATCHED) { client.prefetchQuery(options) }
    }
}

/** [PrefetchQuery] for an infinite query (TanStack `usePrefetchInfiniteQuery`); `pages` loads more than one. */
@Composable
public fun <TPage : Any, TParam> PrefetchInfiniteQuery(
    options: InfiniteQueryOptions<TPage, TParam>,
    client: QueryClient = LocalQueryClient.current,
) {
    remember(client, options.queryKey) {
        if (client.queryState(options.queryKey) != null) return@remember null
        client.scope.launch(start = CoroutineStart.UNDISPATCHED) { client.prefetchInfiniteQuery(options) }
    }
}

/** True while the client restores a persisted cache (W5-05, TanStack `useIsRestoring`); queries wait meanwhile. */
@Composable
public fun rememberIsRestoring(client: QueryClient = LocalQueryClient.current): State<Boolean> =
    client.isRestoring.collectAsStateWithLifecycle()

/** The last value shown by a composable, kept across frames. */
private class Held<V> {
    var value: V? = null
}

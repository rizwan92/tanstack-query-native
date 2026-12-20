package querynative.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.ProvidableCompositionLocal
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.StateFlow
import querynative.InfiniteQueryObserver
import querynative.InfiniteQueryOptions
import querynative.InfiniteQueryResult
import querynative.MutationObserver
import querynative.MutationOptions
import querynative.MutationResult
import querynative.QueryClient
import querynative.QueryObserver
import querynative.QueryOptions
import querynative.QueryResult

/** The [QueryClient] provided by the nearest [QueryClientProvider]. */
public val LocalQueryClient: ProvidableCompositionLocal<QueryClient> = staticCompositionLocalOf {
    error("No QueryClient: wrap your content in QueryClientProvider(client) { ... }")
}

/**
 * Provides [client] to [content]. The client already follows focus and network from creation (D08); leaving
 * composition does not stop it, because the client is usually shared by the whole app.
 */
@Composable
public fun QueryClientProvider(client: QueryClient, content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalQueryClient provides client, content = content)
}

/**
 * Observes a query while the lifecycle is at least STARTED (the query is active only then). Options can change
 * on every recomposition; a new key moves to that query (with `placeholderData` you keep the previous data).
 */
@Composable
public fun <T : Any> rememberQuery(
    options: QueryOptions<T>,
    client: QueryClient = LocalQueryClient.current,
): State<QueryResult<T>> = rememberQuery(options, client) { it }

/** Like [rememberQuery] with an observer-level [select] transform. */
@Composable
public fun <T : Any, R> rememberQuery(
    options: QueryOptions<T>,
    client: QueryClient = LocalQueryClient.current,
    select: (T) -> R,
): State<QueryResult<R>> {
    val observer = remember(client) { QueryObserver(client, options, select) }
    SideEffect { observer.setOptions(options, select) }
    // Reading the delivered result makes this frame recompose on every delivery; what we show is the optimistic result
    // for the options of this frame (TanStack `useBaseQuery`): the first frame already shows the fetch that subscribing
    // starts, and a new key shows its own query before the observer moves to it.
    observer.result.collectWhileStarted(observer, observer::subscribe, observer::unsubscribe).value
    return rememberUpdatedState(observer.getOptimisticResult(options))
}

/** Observes an infinite query while STARTED; the result has `fetchNextPage()` and `hasNextPage`. */
@Composable
public fun <TPage : Any, TParam> rememberInfiniteQuery(
    options: InfiniteQueryOptions<TPage, TParam>,
    client: QueryClient = LocalQueryClient.current,
): State<InfiniteQueryResult<TPage, TParam>> {
    val observer = remember(client) { InfiniteQueryObserver(client, options) }
    SideEffect { observer.setOptions(options) }
    observer.result.collectWhileStarted(observer, observer::subscribe, observer::unsubscribe).value
    return rememberUpdatedState(observer.getOptimisticResult(options))
}

/** A mutation observer that survives recomposition, and its state. Call `mutate` on [MutationHandle.observer]. */
@Composable
public fun <TData, TVariables, TContext> rememberMutation(
    options: MutationOptions<TData, TVariables, TContext>,
    client: QueryClient = LocalQueryClient.current,
): MutationHandle<TData, TVariables, TContext> {
    val observer = remember(client) { client.mutation(options) }
    SideEffect { observer.setOptions(options) }
    // W3-06: keep the current mutation in the cache while on screen; afterwards it is collected after its gcTime.
    DisposableEffect(observer) {
        observer.subscribe()
        onDispose { observer.unsubscribe() }
    }
    val state by observer.state.collectAsState()
    return MutationHandle(observer, state)
}

/** What [rememberMutation] returns: the observer (to call `mutate`) and its current state. */
public class MutationHandle<TData, TVariables, TContext> internal constructor(
    /** The observer: `mutate`, `mutateAsync`, `reset`. */
    public val observer: MutationObserver<TData, TVariables, TContext>,
    /** Current state. */
    public val state: MutationResult<TData, TVariables, TContext>,
) {
    /** Shortcut for [MutationObserver.mutate] without per-call hooks. */
    public fun mutate(variables: TVariables): Unit = observer.mutate(variables)

    /** Shortcut for [MutationObserver.reset]. */
    public fun reset(): Unit = observer.reset()
}

/** Collects [this] and keeps the observer subscribed while the lifecycle is at least STARTED. */
@Composable
private fun <V> StateFlow<V>.collectWhileStarted(key: Any, subscribe: () -> Unit, unsubscribe: () -> Unit): State<V> {
    val lifecycleOwner = LocalLifecycleOwner.current
    LaunchedEffect(key, lifecycleOwner) {
        lifecycleOwner.repeatOnLifecycle(Lifecycle.State.STARTED) {
            subscribe()
            try {
                awaitCancellation()
            } finally {
                unsubscribe()
            }
        }
    }
    return collectAsStateWithLifecycle(lifecycleOwner = lifecycleOwner)
}

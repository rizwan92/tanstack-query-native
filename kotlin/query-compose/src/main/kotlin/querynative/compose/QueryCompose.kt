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
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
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
    // What we show is the optimistic result for this frame's options (TanStack `useBaseQuery`): the first frame already
    // shows the fetch that subscribing starts, and a new key shows its own query before the observer moves to it.
    return observeWhileStarted(observer, observer.result, attach = { observer.subscribe(); observer::unsubscribe }) {
        observer.getOptimisticResult(options)
    }
}

/** Observes an infinite query while STARTED; the result has `fetchNextPage()` and `hasNextPage`. */
@Composable
public fun <TPage : Any, TParam> rememberInfiniteQuery(
    options: InfiniteQueryOptions<TPage, TParam>,
    client: QueryClient = LocalQueryClient.current,
): State<InfiniteQueryResult<TPage, TParam>> {
    val observer = remember(client) { InfiniteQueryObserver(client, options) }
    SideEffect { observer.setOptions(options) }
    return observeWhileStarted(observer, observer.result, attach = { observer.subscribe(); observer::unsubscribe }) {
        observer.getOptimisticResult(options)
    }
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
        // Leaving also forgets the current mutation, so per-call `mutate` hooks no longer run (TanStack: they need a
        // listener); option hooks and the mutation itself still finish.
        onDispose {
            observer.unsubscribe()
            observer.reset()
        }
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

/**
 * Keeps an observer attached while the lifecycle is at least STARTED ([attach] returns the detach function) and
 * returns [shownNow] for this frame. A delivery on [delivered] recomposes the caller only when [shownNow] then gives
 * a different value, so equal deliveries cost no frame.
 */
@Composable
internal fun <V, S> observeWhileStarted(
    key: Any,
    delivered: StateFlow<V>,
    attach: () -> () -> Unit,
    shownNow: () -> S,
): State<S> {
    val lifecycleOwner = LocalLifecycleOwner.current
    LaunchedEffect(key, lifecycleOwner) {
        lifecycleOwner.repeatOnLifecycle(Lifecycle.State.STARTED) {
            val detach = attach()
            try {
                awaitCancellation()
            } finally {
                detach()
            }
        }
    }
    val shown = shownNow()
    val latest = rememberUpdatedState(shownNow)
    val changes = remember(key) { delivered.map { latest.value() }.distinctUntilChanged() }
    changes.collectAsStateWithLifecycle(initialValue = shown, lifecycleOwner = lifecycleOwner).value
    return rememberUpdatedState(shown)
}

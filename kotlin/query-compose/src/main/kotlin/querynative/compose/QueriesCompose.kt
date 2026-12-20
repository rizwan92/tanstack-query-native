package querynative.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.awaitCancellation
import querynative.QueriesItem
import querynative.QueriesObserver
import querynative.QueryClient
import querynative.QueryResult

/**
 * Observes a list of queries while the lifecycle is at least STARTED (W4-03, TanStack `useQueries`). The list can
 * change on every recomposition (entries are matched by key); [combine] derives one value from the results and runs
 * again only when a result or the function changed (W4-02), so pass a stable function to keep the value's identity.
 */
@Composable
public fun <R> rememberQueries(
    queries: List<QueriesItem>,
    client: QueryClient = LocalQueryClient.current,
    combine: (List<QueryResult<Any?>>) -> R,
): State<R> {
    val observer = remember(client) { QueriesObserver(client, queries, combine) }
    SideEffect { observer.setQueries(queries, combine) }
    val lifecycleOwner = LocalLifecycleOwner.current
    LaunchedEffect(observer, lifecycleOwner) {
        lifecycleOwner.repeatOnLifecycle(Lifecycle.State.STARTED) {
            val handle = observer.subscribe { }
            try {
                awaitCancellation()
            } finally {
                handle.dispose()
            }
        }
    }
    observer.result.collectAsStateWithLifecycle(lifecycleOwner = lifecycleOwner).value
    // As in rememberQuery: show the optimistic results for this frame's list (TanStack `useQueries`).
    return rememberUpdatedState(observer.getOptimisticResult(queries, combine).combined())
}

/** Like [rememberQueries] without combine: the list of entry results, in order. */
@Composable
public fun rememberQueries(
    queries: List<QueriesItem>,
    client: QueryClient = LocalQueryClient.current,
): State<List<QueryResult<Any?>>> = rememberQueries(queries, client, identity)

private val identity: (List<QueryResult<Any?>>) -> List<QueryResult<Any?>> = { it }

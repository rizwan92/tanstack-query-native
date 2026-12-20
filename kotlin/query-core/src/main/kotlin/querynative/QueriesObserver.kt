package querynative

import kotlinx.coroutines.DisposableHandle
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow

/**
 * One entry of a [QueriesObserver] list (W4-01): plain [QueryOptions], or options with a per-entry `select`
 * ([SelectedQuery], made with [withSelect]).
 */
public sealed interface QueriesItem

/** Query options with an observer-level `select` for one entry of a [QueriesObserver] list (W4-04, B21). */
public class SelectedQuery<T : Any, R> internal constructor(
    /** The options. */
    public val options: QueryOptions<T>,
    /** Transforms the data for this entry only. */
    public val select: (T) -> R,
) : QueriesItem {
    internal fun newObserver(client: QueryClient): QueryObserver<T, R> = QueryObserver(client, options, select)

    @Suppress("UNCHECKED_CAST")
    internal fun applyTo(observer: QueryObserver<*, *>) = (observer as QueryObserver<T, R>).setOptions(options, select)

    @Suppress("UNCHECKED_CAST")
    internal fun optimisticResult(observer: QueryObserver<*, *>): QueryResult<Any?> =
        (observer as QueryObserver<T, R>).getOptimisticResult(options)

    internal fun hash(client: QueryClient): String = client.resolve(options).queryHash
}

/** This entry with an observer-level [select] (W4-04): `QueryOptions(key) { api.user() }.withSelect { it.name }`. */
public fun <T : Any, R> QueryOptions<T>.withSelect(select: (T) -> R): SelectedQuery<T, R> = SelectedQuery(this, select)

/** One stable identity function, so that the select memo of an entry without `select` survives `setQueries`. */
private val identitySelect: (Any) -> Any = { it }

@Suppress("UNCHECKED_CAST")
private fun QueriesItem.selected(): SelectedQuery<*, *> = when (this) {
    is SelectedQuery<*, *> -> this
    is QueryOptions<*> -> SelectedQuery(this as QueryOptions<Any>, identitySelect)
}

/** The results of a list of queries, read without subscribing ([QueriesObserver.getOptimisticResult], W3-13). */
public class OptimisticQueriesResult<R> internal constructor(
    /** One result per entry, in the given order. */
    public val results: List<QueryResult<Any?>>,
    private val combineFn: (List<QueryResult<Any?>>) -> R,
) {
    /** The combined value of [results] (or of [input]); memoised like [QueriesObserver.getCombinedResult] (W4-02). */
    public fun combined(input: List<QueryResult<Any?>> = results): R = combineFn(input)
}

/**
 * Watches a list of queries (W4-01, TanStack `QueriesObserver` / `useQueries`). Every entry is a full
 * [QueryObserver], so it keeps every single-query rule (W4-04). The result is the list of entry results in the given
 * order; [combine] derives one value from it, re-run only when a result or the combine function changed (W4-02).
 *
 * The children are subscribed while at least one listener is subscribed ([subscribe]). A listener receives the list
 * whenever the combined value changes, or when an entry whose `throwOnError` says to throw gets a new error.
 * [result] holds the latest delivered combined value. Prefer [QueryClient.watchQueries] in coroutine code.
 */
public class QueriesObserver<R>(
    private val client: QueryClient,
    queries: List<QueriesItem>,
    combine: (List<QueryResult<Any?>>) -> R,
) : Subscribable<(List<QueryResult<Any?>>) -> Unit>() {

    private class Slot(val observer: QueryObserver<*, *>, val hash: String)

    private val lock = Any()
    private var combine: (List<QueryResult<Any?>>) -> R = combine
    private var slots: List<Slot> = emptyList()
    private var results: List<QueryResult<Any?>> = emptyList()
    private var active = false
    private var updating = 0

    // W4-02 memo: the last combine input and function, and the value it gave. Shared with optimistic reads.
    private var memoInput: List<QueryResult<Any?>>? = null
    private var memoFn: ((List<QueryResult<Any?>>) -> R)? = null
    private var memoValue: R? = null

    private var combined: R

    private val mutableResult: MutableStateFlow<R>

    /** The latest delivered combined value. */
    public val result: StateFlow<R>

    init {
        slots = queries.map { item ->
            val sel = item.selected()
            Slot(sel.newObserver(client).also(::hook), sel.hash(client))
        }
        results = readResults(slots)
        combined = synchronized(lock) { combineMemo(results, combine) }
        mutableResult = MutableStateFlow(combined)
        result = mutableResult.asStateFlow()
    }

    /** The latest result of every entry, in order (TanStack `getCurrentResult`). */
    public fun getCurrentResult(): List<QueryResult<Any?>> = synchronized(lock) { results }

    /** The combined value of [getCurrentResult]. */
    public fun getCombinedResult(): R = synchronized(lock) { combined }

    /** The query of every entry, in order. */
    public fun getQueries(): List<Query<*>> = synchronized(lock) { slots }.map { it.observer.currentQuery }

    /** The observer of every entry, in order. */
    public fun getObservers(): List<QueryObserver<*, *>> = synchronized(lock) { slots }.map { it.observer }

    /**
     * Replaces the list (W4-01): entries are matched to the current observers by query hash, in order, so a moved
     * entry keeps its observer; new entries get a new observer and observers of removed entries unsubscribe. Equal
     * keys in one list are separate entries that share one query. A new [combine] re-runs the combine.
     */
    public fun setQueries(queries: List<QueriesItem>, combine: (List<QueryResult<Any?>>) -> R = this.combine) {
        val (plan, removed, isActive) = synchronized(lock) {
            this.combine = combine
            val unused = slots.toMutableList()
            val next = queries.map { item ->
                val sel = item.selected()
                val hash = sel.hash(client)
                val reused = unused.firstOrNull { it.hash == hash }?.also { unused.remove(it) }
                sel to (reused?.observer to hash)
            }
            updating++
            Triple(next, unused.toList(), active)
        }
        try {
            val added = mutableListOf<QueryObserver<*, *>>()
            val newSlots = plan.map { (sel, match) ->
                val (reused, hash) = match
                val observer = reused?.also { sel.applyTo(it) } ?: sel.newObserver(client).also { hook(it); added += it }
                Slot(observer, hash)
            }
            removed.forEach { slot ->
                slot.observer.onPublish = null
                if (isActive) slot.observer.unsubscribe()
            }
            synchronized(lock) { slots = newSlots }
            if (isActive) added.forEach { it.subscribe() }
        } finally {
            synchronized(lock) { updating-- }
        }
        refresh(changed = null, deliverNow = false)
    }

    /**
     * The results for [queries] without subscribing or changing this observer (TanStack `getOptimisticResult`):
     * what the first frame of a screen shows. [OptimisticQueriesResult.combined] uses [combine] and the shared memo.
     */
    public fun getOptimisticResult(
        queries: List<QueriesItem>,
        combine: (List<QueryResult<Any?>>) -> R = this.combine,
    ): OptimisticQueriesResult<R> {
        val unused = synchronized(lock) { slots.toMutableList() }
        val results = queries.map { item ->
            val sel = item.selected()
            val hash = sel.hash(client)
            val observer = unused.firstOrNull { it.hash == hash }?.also { unused.remove(it) }?.observer
                ?: sel.newObserver(client)
            sel.optimisticResult(observer)
        }
        return OptimisticQueriesResult(results) { input -> synchronized(lock) { combineMemo(input, combine) } }
    }

    /** Unsubscribes every entry; the observer stays usable and resubscribes with the next listener. */
    public fun destroy() {
        val current = synchronized(lock) {
            if (!active) return
            active = false
            slots
        }
        current.forEach { it.observer.unsubscribe() }
    }

    override fun onSubscribe() {
        val current = synchronized(lock) {
            if (active) return
            active = true
            slots
        }
        current.forEach { it.observer.subscribe() }
        refresh(changed = null, deliverNow = false)
    }

    override fun onUnsubscribe() {
        if (!hasListeners()) destroy()
    }

    // ---- results ----

    private fun hook(observer: QueryObserver<*, *>) {
        observer.onPublish = { refresh(changed = observer, deliverNow = true) }
    }

    @Suppress("UNCHECKED_CAST")
    private fun readResults(from: List<Slot>): List<QueryResult<Any?>> =
        from.map { it.observer.result.value as QueryResult<Any?> }

    /**
     * Reads every entry result and notifies when the combined value changed, or when [changed] got a new error that
     * its `throwOnError` throws. [deliverNow] is true inside a child delivery, which already ran on the notify manager.
     */
    private fun refresh(changed: QueryObserver<*, *>?, deliverNow: Boolean) {
        val snapshot = synchronized(lock) {
            if (updating > 0) return
            val previous = results
            val next = readResults(slots).let { if (it == previous) previous else it }
            val prevCombined = combined
            val nextCombined = replaceEqualDeep(prevCombined, combineMemo(next, combine))
            results = next
            combined = nextCombined
            var notify = nextCombined !== prevCombined
            if (!notify && changed != null) {
                val index = slots.indexOfFirst { it.observer === changed }
                val before = previous.getOrNull(index)
                val after = next.getOrNull(index)
                val error = after?.error
                notify = error != null && error !== before?.error && changed.shouldThrowError()
            }
            if (!notify || !active) return
            next to nextCombined
        }
        val deliver = {
            mutableResult.value = snapshot.second
            currentListeners.forEach { it(snapshot.first) }
        }
        if (deliverNow) deliver() else client.notifyManager.schedule(deliver)
    }

    /** W4-02: re-runs [fn] only when [input] or [fn] changed; must hold [lock]. */
    @Suppress("UNCHECKED_CAST")
    private fun combineMemo(input: List<QueryResult<Any?>>, fn: (List<QueryResult<Any?>>) -> R): R {
        if (memoFn === fn && memoInput == input) return memoValue as R
        val value = replaceEqualDeep(memoValue, fn(input))
        memoInput = input
        memoFn = fn
        memoValue = value
        return value
    }
}

/** A [QueriesObserver] whose result is the list of entry results (no combine). */
public fun QueriesObserver(client: QueryClient, queries: List<QueriesItem>): QueriesObserver<List<QueryResult<Any?>>> =
    QueriesObserver(client, queries, identityCombine)

private val identityCombine: (List<QueryResult<Any?>>) -> List<QueryResult<Any?>> = { it }

/**
 * Observes a list of queries (W4-03): subscribes every entry when collected, unsubscribes when the collector is
 * cancelled, and emits the [combine]d value whenever it changes.
 */
public fun <R> QueryClient.watchQueries(
    queries: List<QueriesItem>,
    combine: (List<QueryResult<Any?>>) -> R,
): Flow<R> = flow {
    val observer = QueriesObserver(this@watchQueries, queries, combine)
    val handle: DisposableHandle = observer.subscribe { }
    try {
        emitAll(observer.result)
    } finally {
        handle.dispose()
    }
}

/** Observes a list of queries; emits the list of entry results, in order. See [watchQueries]. */
public fun QueryClient.watchQueries(queries: List<QueriesItem>): Flow<List<QueryResult<Any?>>> =
    watchQueries(queries, identityCombine)

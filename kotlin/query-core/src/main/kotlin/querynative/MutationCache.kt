package querynative

import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update

/** What changed in a mutation (W3-04): the `action` of a [MutationCacheEvent.Updated] event. */
public enum class MutationAction {
    /** The mutation started (or `onMutate` returned its context). */
    Pending,

    /** An attempt failed and a retry may follow. */
    Failed,

    /** The mutation paused (offline, unfocused retry or waiting for its scope). */
    Pause,

    /** A paused mutation continued. */
    Continue,

    /** The mutation succeeded. */
    Success,

    /** The mutation failed. */
    Error,
}

/** An event of the [MutationCache] (W3-04). */
public sealed class MutationCacheEvent {
    /** The mutation the event is about; null only for [ObserverOptionsUpdated] of an observer that has not mutated. */
    public abstract val mutation: Mutation<*, *, *>?

    /** A mutation was added to the cache. */
    public data class Added(override val mutation: Mutation<*, *, *>) : MutationCacheEvent()

    /** A mutation was removed from the cache. */
    public data class Removed(override val mutation: Mutation<*, *, *>) : MutationCacheEvent()

    /** The mutation's state changed by [action]. */
    public data class Updated(override val mutation: Mutation<*, *, *>, val action: MutationAction) : MutationCacheEvent()

    /** An observer attached to the mutation. */
    public data class ObserverAdded(
        override val mutation: Mutation<*, *, *>,
        val observer: MutationObserver<*, *, *>,
    ) : MutationCacheEvent()

    /** An observer left the mutation. */
    public data class ObserverRemoved(
        override val mutation: Mutation<*, *, *>,
        val observer: MutationObserver<*, *, *>,
    ) : MutationCacheEvent()

    /** An observer was given different options; [mutation] is its current mutation, if any. */
    public data class ObserverOptionsUpdated(
        override val mutation: Mutation<*, *, *>?,
        val observer: MutationObserver<*, *, *>,
    ) : MutationCacheEvent()
}

/**
 * Holds the mutations of one client (W3-04): `client.mutationCache`. Finished mutations stay until their `gcTime`
 * (W3-06). The callbacks (W3-05) run for every mutation, are awaited, and run before the matching option hook:
 * `QueryClient(mutationCache = MutationCache(onError = { error, _, _, mutation -> log(error) }))`.
 * One cache belongs to one client.
 */
public class MutationCache(
    /** Runs when a mutation starts, before its option `onMutate`. */
    public val onMutate: (suspend MutationFunctionContext.(variables: Any?, mutation: Mutation<*, *, *>) -> Unit)? = null,
    /** Runs after success, before the option `onSuccess`. */
    public val onSuccess: (
        suspend MutationFunctionContext.(data: Any?, variables: Any?, context: Any?, mutation: Mutation<*, *, *>) -> Unit
    )? = null,
    /** Runs after failure, before the option `onError`. */
    public val onError: (
        suspend MutationFunctionContext.(error: Throwable, variables: Any?, context: Any?, mutation: Mutation<*, *, *>) -> Unit
    )? = null,
    /** Runs after success or failure, before the option `onSettled`. */
    public val onSettled: (
        suspend MutationFunctionContext.(
            data: Any?,
            error: Throwable?,
            variables: Any?,
            context: Any?,
            mutation: Mutation<*, *, *>,
        ) -> Unit
    )? = null,
) : Subscribable<(MutationCacheEvent) -> Unit>() {
    private val lock = Any()
    private val mutations = LinkedHashSet<Mutation<*, *, *>>()
    private val scopes = HashMap<String, MutableList<Mutation<*, *, *>>>()
    private val scopeChanges = MutableStateFlow(0L)

    @Volatile
    private var owner: QueryClient? = null

    internal val client: QueryClient get() = checkNotNull(owner) { "This MutationCache is not attached to a QueryClient" }

    internal fun attach(client: QueryClient) {
        synchronized(lock) {
            require(owner == null || owner === client) { "A MutationCache belongs to one QueryClient" }
            owner = client
        }
    }

    /**
     * A new mutation with [options] merged over the defaults (B45). Without [state] it is idle: run it with
     * [Mutation.execute]. With a [state] (W5-02, as `hydrate` does) it starts from that state; a `Pending` state makes
     * it a restored mutation that [QueryClient.resumePausedMutations] or [Mutation.resume] runs.
     */
    public fun <TData, TVariables, TContext> build(
        options: MutationOptions<TData, TVariables, TContext>,
        state: MutationState<TData, TVariables, TContext>? = null,
    ): Mutation<TData, TVariables, TContext> {
        val merged = client.mergeMutationOptions(options)
        val mutation = Mutation(client, this, merged, state)
        synchronized(lock) {
            mutations += mutation
            merged.scope?.let { scopes.getOrPut(it) { mutableListOf() } += mutation }
        }
        notify(MutationCacheEvent.Added(mutation))
        client.notifyChange()
        mutation.scheduleGc()
        return mutation
    }

    /** Every mutation, in creation order. */
    public fun getAll(): List<Mutation<*, *, *>> = synchronized(lock) { mutations.toList() }

    /** The first mutation matching [filters]; the key matches exactly unless `exact = false` is given. */
    public fun find(filters: MutationFilters): Mutation<*, *, *>? {
        val f = if (filters.exact == null) filters.copy(exact = true) else filters
        return getAll().firstOrNull(f::matches)
    }

    /** Every mutation matching [filters] (prefix key match by default). */
    public fun findAll(filters: MutationFilters = MutationFilters()): List<Mutation<*, *, *>> = getAll().filter(filters::matches)

    /** True while [mutation] is in this cache. */
    public fun contains(mutation: Mutation<*, *, *>): Boolean = synchronized(lock) { mutation in mutations }

    /** Removes [mutation] (and its scope entry). Sends [MutationCacheEvent.Removed] even when it was already gone. */
    public fun remove(mutation: Mutation<*, *, *>) {
        val removed = synchronized(lock) {
            val had = mutations.remove(mutation)
            if (had) {
                mutation.scopeId?.let { id ->
                    val list = scopes[id]
                    if (list != null) {
                        list.remove(mutation)
                        if (list.isEmpty()) scopes.remove(id)
                    }
                }
            }
            had
        }
        if (removed) {
            mutation.destroy()
            scopeChanged()
        }
        notify(MutationCacheEvent.Removed(mutation))
        client.notifyChange()
    }

    /** Removes every mutation; listeners hear one `Removed` per mutation after all are gone. */
    public fun clear() {
        client.notifyManager.batch {
            val all = synchronized(lock) {
                mutations.toList().also {
                    mutations.clear()
                    scopes.clear()
                }
            }
            all.forEach { it.destroy() }
            scopeChanged()
            all.forEach { notify(MutationCacheEvent.Removed(it)) }
            client.notifyChange()
        }
    }

    /** Sends [event] to every listener; a throwing listener is reported to the client's error handler. */
    public fun notify(event: MutationCacheEvent) {
        currentListeners.forEach { listener ->
            try {
                listener(event)
            } catch (e: Exception) {
                owner?.errorHandler?.invoke(e)
            }
        }
    }

    /** W5-03: starts every restored pending mutation that nothing has resumed yet; returns their runs. */
    internal fun resumeRestored(): List<Deferred<*>> = getAll().filter { it.isRestoredWaiting }.map { mutation ->
        // Undispatched: the restored mutation leaves its paused state inside this call, like a live one.
        client.scope.async(start = CoroutineStart.UNDISPATCHED) { mutation.resume() }
    }

    /** B42: true when [mutation] has no scope, or is the first pending mutation of its scope. */
    internal fun canRun(mutation: Mutation<*, *, *>): Boolean {
        val id = mutation.scopeId ?: return true
        return synchronized(lock) {
            val first = scopes[id]?.firstOrNull { it.state.value.status == MutationStatus.Pending }
            first == null || first === mutation
        }
    }

    /** Suspends until [mutation] may run (B42). */
    internal suspend fun awaitTurn(mutation: Mutation<*, *, *>) {
        scopeChanges.first { canRun(mutation) }
    }

    /** A mutation settled or left: queued scoped mutations check their turn again. */
    internal fun scopeChanged() {
        scopeChanges.update { it + 1 }
    }
}

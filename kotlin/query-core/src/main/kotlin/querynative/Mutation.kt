package querynative

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes

/** Life-cycle of a mutation. */
public enum class MutationStatus {
    /** Not started (or reset). */
    Idle,

    /** Running, or waiting (see [MutationState.isPaused]). */
    Pending,

    /** Finished with data. */
    Success,

    /** Finished with an error. */
    Error,
}

/** Client-wide mutation defaults. Null = built-in default. */
public data class MutationDefaults(
    /** Retry policy; default no retry. */
    val retry: RetryPolicy? = null,
    /** Delay between retries. */
    val retryDelay: RetryDelay? = null,
    /** Network mode; default [NetworkMode.Online]. */
    val networkMode: NetworkMode? = null,
    /** How long a finished mutation without observers stays in the mutation cache (W3-06); default 5 min. */
    val gcTime: Duration? = null,
) {
    init {
        requireNonNegative(gcTime, "gcTime")
    }
}

/**
 * What a mutation function and its hooks receive as their receiver (W2-06): the [client], the mutation's [meta] and
 * its [mutationKey]. `MutationOptions<Todo, NewTodo, Unit>(meta = mapOf("a" to 1)) { vars -> api.add(vars, meta) }`.
 */
public class MutationFunctionContext internal constructor(
    /** The client running the mutation. */
    public val client: QueryClient,
    /** The mutation's `meta` (current options), or null. */
    public val meta: QueryMeta?,
    /** The mutation's key, or null. */
    public val mutationKey: QueryKey?,
)

/**
 * Options for a mutation (SPEC §7). Hooks may suspend; `onMutate`'s return value is the `context` passed to
 * the others. The function and hooks run with a [MutationFunctionContext] receiver (W2-06).
 * The function can be a trailing lambda: `MutationOptions<Todo, NewTodo, Unit> { api.add(it) }`.
 */
public data class MutationOptions<TData, TVariables, TContext>(
    /** Optional key, for defaults and filters. */
    val mutationKey: QueryKey? = null,
    /** Runs before the function; returns the context (e.g. a snapshot for rollback). */
    val onMutate: (suspend MutationFunctionContext.(variables: TVariables) -> TContext)? = null,
    /** Runs after success. */
    val onSuccess: (suspend MutationFunctionContext.(data: TData, variables: TVariables, context: TContext?) -> Unit)? = null,
    /** Runs after failure. */
    val onError: (suspend MutationFunctionContext.(error: Throwable, variables: TVariables, context: TContext?) -> Unit)? = null,
    /** Runs after success or failure. */
    val onSettled: (
        suspend MutationFunctionContext.(data: TData?, error: Throwable?, variables: TVariables, context: TContext?) -> Unit
    )? = null,
    /** Retry policy; default no retry. */
    val retry: RetryPolicy? = null,
    /** Delay between retries. */
    val retryDelay: RetryDelay? = null,
    /** Network mode; default [NetworkMode.Online]. */
    val networkMode: NetworkMode? = null,
    /** Mutations with the same scope id run one at a time, in call order (B42). */
    val scope: String? = null,
    /** How long the finished mutation without observers stays in the mutation cache (W3-06); default 5 min. */
    val gcTime: Duration? = null,
    /** Free-form metadata, readable as [Mutation.meta] and in the [MutationFunctionContext] (W2-06). */
    val meta: QueryMeta? = null,
    /** Performs the write. */
    val mutationFn: (suspend MutationFunctionContext.(variables: TVariables) -> TData)? = null,
) {
    init {
        requireNonNegative(gcTime, "gcTime")
    }

    /** These options overridden by every non-null field of [other]. */
    public fun mergedWith(other: MutationOptions<TData, TVariables, TContext>): MutationOptions<TData, TVariables, TContext> =
        MutationOptions(
            mutationKey = other.mutationKey ?: mutationKey,
            onMutate = other.onMutate ?: onMutate,
            onSuccess = other.onSuccess ?: onSuccess,
            onError = other.onError ?: onError,
            onSettled = other.onSettled ?: onSettled,
            retry = other.retry ?: retry,
            retryDelay = other.retryDelay ?: retryDelay,
            networkMode = other.networkMode ?: networkMode,
            scope = other.scope ?: scope,
            gcTime = other.gcTime ?: gcTime,
            meta = other.meta ?: meta,
            mutationFn = other.mutationFn ?: mutationFn,
        )
}

/** State of one mutation run (SPEC §7). */
public data class MutationState<out TData, out TVariables, out TContext>(
    /** Idle, pending, success or error. */
    val status: MutationStatus = MutationStatus.Idle,
    /** Result data. */
    val data: TData? = null,
    /** Error. */
    val error: Throwable? = null,
    /** Variables of the call. */
    val variables: TVariables? = null,
    /** Value returned by `onMutate`. */
    val context: TContext? = null,
    /** Failed attempts. */
    val failureCount: Int = 0,
    /** Error of the last failed attempt. */
    val failureReason: Throwable? = null,
    /** Waiting for the network or for its scope. */
    val isPaused: Boolean = false,
    /** Clock time (ms) of the call; 0 when idle. */
    val submittedAt: Long = 0,
) {
    /** Not started. */
    val isIdle: Boolean get() = status == MutationStatus.Idle

    /** Running or waiting. */
    val isPending: Boolean get() = status == MutationStatus.Pending

    /** Finished with data. */
    val isSuccess: Boolean get() = status == MutationStatus.Success

    /** Finished with an error. */
    val isError: Boolean get() = status == MutationStatus.Error
}

/** What a [MutationObserver] exposes. */
public typealias MutationResult<TData, TVariables, TContext> = MutationState<TData, TVariables, TContext>

/**
 * One mutation in the client's [MutationCache]: built idle by [MutationCache.build], run once by [execute]. It stays in
 * the cache until `gcTime` after it settled with no observer, or after its last observer left (W3-06).
 */
public class Mutation<TData, TVariables, TContext> internal constructor(
    private val client: QueryClient,
    private val cache: MutationCache,
    options: MutationOptions<TData, TVariables, TContext>,
    /** W5-02: a hydrated state; a `Pending` one makes this a restored mutation that [resume] runs. */
    initialState: MutationState<TData, TVariables, TContext>? = null,
) {
    private val lock = Any()
    private val listeners = CopyOnWriteArrayList<() -> Unit>()
    private val observers = mutableListOf<MutationObserver<*, *, *>>()
    private val mutableState = MutableStateFlow(initialState ?: MutationState())

    /** W5-03: restored as pending and not yet resumed; [resume] runs it once. */
    private val restoredWaiting = AtomicBoolean(initialState?.status == MutationStatus.Pending)

    /** True while this is a restored pending mutation that nothing has resumed yet (W5-03). */
    internal val isRestoredWaiting: Boolean get() = restoredWaiting.get()
    private val done = CompletableDeferred<Unit>().also {
        // A hydrated mutation that already settled is done; it never runs here.
        val status = initialState?.status
        if (status == MutationStatus.Success || status == MutationStatus.Error) it.complete(Unit)
    }
    private var gcTime: Duration = options.gcTime ?: DEFAULT_GC_TIME
    private var gcJob: Job? = null
    private var removed = false

    /** Hooks are read when they run, so [setOptions] reaches a running mutation (D22). */
    @Volatile
    private var currentOptions: MutationOptions<TData, TVariables, TContext> = options

    internal val scopeId: String? = options.scope

    /** The options (defaults merged) this mutation runs with. */
    public val options: MutationOptions<TData, TVariables, TContext> get() = currentOptions

    /** Key from the options. */
    public val mutationKey: QueryKey? get() = currentOptions.mutationKey

    /** `meta` from the current options; [MutationObserver.setOptions] updates it while running (W2-06, D22). */
    public val meta: QueryMeta? get() = currentOptions.meta

    /** Current state; `Idle` until [execute]. */
    public val state: StateFlow<MutationState<TData, TVariables, TContext>> = mutableState.asStateFlow()

    /** Number of observers attached (W3-06: a mutation with observers is never collected). */
    public val observerCount: Int get() = synchronized(lock) { observers.size }

    /** A fresh context, so hooks see the current options' meta. */
    private fun functionContext() = MutationFunctionContext(client, currentOptions.meta, currentOptions.mutationKey)

    /** New options for this run; the scope stays the one it was queued in (D22). Keeps the largest `gcTime`. */
    internal fun setOptions(newOptions: MutationOptions<TData, TVariables, TContext>) {
        currentOptions = newOptions
        synchronized(lock) {
            val t = newOptions.gcTime ?: DEFAULT_GC_TIME
            if (t > gcTime) gcTime = t
        }
    }

    /** Suspends until this mutation has finished (success, error or cancellation). */
    internal suspend fun awaitDone() {
        done.await()
    }

    internal fun addListener(listener: () -> Unit) {
        listeners += listener
    }

    internal fun removeListener(listener: () -> Unit) {
        listeners -= listener
    }

    /** Attaches [observer]: the mutation is not collected while it has observers. Adding one twice is a no-op. */
    public fun addObserver(observer: MutationObserver<*, *, *>) {
        val added = synchronized(lock) {
            if (observer in observers) {
                false
            } else {
                observers += observer
                gcJob?.cancel()
                gcJob = null
                true
            }
        }
        if (added) cache.notify(MutationCacheEvent.ObserverAdded(this, observer))
    }

    /** Detaches [observer]; with none left the mutation is collected after `gcTime` (once settled). */
    public fun removeObserver(observer: MutationObserver<*, *, *>) {
        synchronized(lock) { observers.remove(observer) }
        if (cache.contains(this)) scheduleGc()
        cache.notify(MutationCacheEvent.ObserverRemoved(this, observer))
    }

    internal val hasGcScheduled: Boolean get() = synchronized(lock) { gcJob?.isActive == true }

    /** W3-06: removal after `gcTime` when there are no observers; a pending mutation waits until it settles. */
    internal fun scheduleGc() {
        synchronized(lock) {
            gcJob?.cancel()
            gcJob = null
            if (observers.isNotEmpty() || removed || gcTime.isInfinite()) return
            val delayMs = gcTime.inWholeMilliseconds
            gcJob = client.scope.launch {
                client.clock.sleep(delayMs)
                val collect = synchronized(lock) {
                    observers.isEmpty() && !removed && mutableState.value.status != MutationStatus.Pending
                }
                if (collect) cache.remove(this@Mutation)
            }
        }
    }

    /** Called by the cache on removal: no more collection timers. */
    internal fun destroy() {
        synchronized(lock) {
            removed = true
            gcJob?.cancel()
            gcJob = null
        }
    }

    private fun update(
        action: MutationAction,
        reducer: (MutationState<TData, TVariables, TContext>) -> MutationState<TData, TVariables, TContext>,
    ) {
        mutableState.update(reducer)
        listeners.forEach { it() }
        cache.notify(MutationCacheEvent.Updated(this, action))
        client.notifyChange()
    }

    /**
     * Runs the mutation with [variables] (B38–B43, W3-05): cache `onMutate`, option `onMutate`, then the function
     * (waiting for its scope and the network), then cache and option hooks. Returns the data or throws. A mutation
     * runs once.
     */
    public suspend fun execute(variables: TVariables): TData {
        val start = currentOptions
        val networkMode = start.networkMode ?: NetworkMode.Online
        check(mutableState.value.status == MutationStatus.Idle) { "A mutation runs once; build a new one" }
        update(MutationAction.Pending) {
            MutationState(
                status = MutationStatus.Pending,
                variables = variables,
                isPaused = !cache.canRun(this) || !client.canStart(networkMode),
                submittedAt = client.clock.now(),
            )
        }
        return run(start, networkMode, variables) {
            var context: TContext? = null
            cache.onMutate?.invoke(functionContext(), variables, this)
            start.onMutate?.let { onMutate ->
                context = onMutate(functionContext(), variables)
                update(MutationAction.Pending) { it.copy(context = context) }
            }
            context
        }
    }

    /**
     * Runs a restored (hydrated) pending mutation with its stored variables and context (W5-03, TanStack `continue`).
     * `onMutate` does not run again; the function comes from the options, usually from `setMutationDefaults` for its
     * key. Any other mutation is not started again: this waits until it settles and returns its data or throws its
     * error.
     */
    @Suppress("UNCHECKED_CAST")
    public suspend fun resume(): TData {
        if (!restoredWaiting.compareAndSet(true, false)) {
            check(mutableState.value.status != MutationStatus.Idle) { "This mutation never ran; use execute" }
            awaitDone()
            val s = mutableState.value
            s.error?.let { throw it }
            return s.data as TData
        }
        val start = currentOptions
        val networkMode = start.networkMode ?: NetworkMode.Online
        update(MutationAction.Pending) { it.copy(isPaused = !cache.canRun(this) || !client.canStart(networkMode)) }
        val restored = mutableState.value
        return run(start, networkMode, restored.variables as TVariables) { restored.context }
    }

    private suspend fun run(
        start: MutationOptions<TData, TVariables, TContext>,
        networkMode: NetworkMode,
        variables: TVariables,
        prepare: suspend () -> TContext?,
    ): TData {
        var context: TContext? = null
        try {
            context = prepare()
            cache.awaitTurn(this)
            if (client.canStart(networkMode) && mutableState.value.isPaused) {
                update(MutationAction.Continue) { it.copy(isPaused = false) }
            }
            val fn = currentOptions.mutationFn ?: throw IllegalStateException("No mutationFn: pass one or use setMutationDefaults")
            val data = runWithRetry(
                clock = client.clock,
                retry = start.retry ?: RetryPolicy.Never,
                retryDelay = start.retryDelay ?: RetryDelay.Exponential,
                canStart = { client.canStart(networkMode) },
                // W2-08: retries also wait for focus. D33: resumePausedMutations() does not override the wait.
                canContinue = { client.canContinue(networkMode) },
                awaitContinue = { client.awaitContinue(networkMode) },
                onPause = { update(MutationAction.Pause) { it.copy(isPaused = true) } },
                onContinue = { update(MutationAction.Continue) { it.copy(isPaused = false) } },
                onFail = { count, error -> update(MutationAction.Failed) { it.copy(failureCount = count, failureReason = error) } },
            ) { fn(functionContext(), variables) }
            cache.onSuccess?.invoke(functionContext(), data, variables, context, this)
            currentOptions.onSuccess?.invoke(functionContext(), data, variables, context)
            cache.onSettled?.invoke(functionContext(), data, null, variables, context, this)
            currentOptions.onSettled?.invoke(functionContext(), data, null, variables, context)
            update(MutationAction.Success) {
                it.copy(
                    status = MutationStatus.Success,
                    data = data,
                    error = null,
                    failureCount = 0,
                    failureReason = null,
                    isPaused = false,
                )
            }
            return data
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            try {
                // D21: a throwing hook here keeps the mutation's error; the hook's error goes to the error handler.
                runErrorPathHook { cache.onError?.invoke(functionContext(), e, variables, context, this) }
                runErrorPathHook { currentOptions.onError?.invoke(functionContext(), e, variables, context) }
                runErrorPathHook { cache.onSettled?.invoke(functionContext(), null, e, variables, context, this) }
                runErrorPathHook { currentOptions.onSettled?.invoke(functionContext(), null, e, variables, context) }
            } finally {
                update(MutationAction.Error) { it.copy(status = MutationStatus.Error, error = e, isPaused = false) }
            }
            throw e
        } finally {
            cache.scopeChanged()
            scheduleGc()
            done.complete(Unit)
        }
    }

    private suspend fun runErrorPathHook(hook: suspend () -> Unit) {
        try {
            hook()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            client.errorHandler(e)
        }
    }

    override fun toString(): String = "Mutation(${currentOptions.mutationKey})"

    private companion object {
        val DEFAULT_GC_TIME: Duration = 5.minutes
    }
}

/**
 * Runs mutations and exposes the state of the latest call. [mutate] is fire-and-forget (errors only reported);
 * [mutateAsync] returns or throws. Mutations run in the client scope: leaving the caller does not cancel them.
 * While [subscribe]d the observer keeps its current mutation in the cache; [unsubscribe] lets it be collected after
 * `gcTime` (W3-06). Its [state] is delivered through the client's [NotifyManager].
 */
public class MutationObserver<TData, TVariables, TContext>(
    private val client: QueryClient,
    options: MutationOptions<TData, TVariables, TContext>,
) {
    private val lock = Any()
    private var currentOptions = options
    private var current: Mutation<TData, TVariables, TContext>? = null
    private var subscribed = false
    private val listener: () -> Unit = { sync() }
    private val mutableState = MutableStateFlow(MutationState<TData, TVariables, TContext>())

    /** State of the latest call; `Idle` before the first call and after [reset]. */
    public val state: StateFlow<MutationResult<TData, TVariables, TContext>> = mutableState.asStateFlow()

    /** The options given last. */
    public val options: MutationOptions<TData, TVariables, TContext> get() = synchronized(lock) { currentOptions }

    /** The mutation of the latest call, or null. */
    public val currentMutation: Mutation<TData, TVariables, TContext>? get() = synchronized(lock) { current }

    /** Keeps the current (and every later) mutation in the cache until [unsubscribe]. Idempotent. */
    public fun subscribe() {
        val m = synchronized(lock) {
            if (subscribed) return
            subscribed = true
            current
        }
        m?.addObserver(this)
        sync()
    }

    /** Lets the current mutation be collected after its `gcTime` (W3-06). Idempotent. */
    public fun unsubscribe() {
        val m = synchronized(lock) {
            if (!subscribed) return
            subscribed = false
            current
        }
        m?.removeObserver(this)
    }

    /**
     * Replaces the options. Different options send [MutationCacheEvent.ObserverOptionsUpdated]. The new hooks also
     * apply to a mutation that is still pending (D22); a settled mutation keeps its options. A new `mutationKey`
     * (both old and new set and different) resets this observer to `Idle`.
     */
    public fun setOptions(options: MutationOptions<TData, TVariables, TContext>) {
        val (previous, running) = synchronized(lock) {
            val prev = currentOptions
            currentOptions = options
            prev to current
        }
        if (options != previous) client.mutationCache.notify(MutationCacheEvent.ObserverOptionsUpdated(running, this))
        val keyChanged = previous.mutationKey != null && options.mutationKey != null && previous.mutationKey != options.mutationKey
        if (keyChanged) {
            reset()
        } else if (running != null && running.state.value.status == MutationStatus.Pending) {
            running.setOptions(client.mergeMutationOptions(options))
        }
    }

    private fun sync() {
        client.notifyManager.schedule {
            synchronized(lock) {
                val m = current ?: return@schedule
                mutableState.value = m.state.value
            }
        }
    }

    private fun start(): Mutation<TData, TVariables, TContext> {
        val opts = synchronized(lock) { currentOptions }
        val mutation = client.mutationCache.build(opts)
        val (previous, isSubscribed) = synchronized(lock) {
            val prev = current
            prev?.removeListener(listener)
            current = mutation
            mutation.addListener(listener)
            prev to subscribed
        }
        if (isSubscribed) {
            previous?.removeObserver(this)
            mutation.addObserver(this)
        }
        return mutation
    }

    private fun isLatest(mutation: Mutation<*, *, *>) = synchronized(lock) { current === mutation }

    /**
     * Runs the mutation without waiting. Per-call hooks run after the option hooks, and only if this is still
     * the latest call of this observer (B44).
     */
    public fun mutate(
        variables: TVariables,
        onSuccess: (suspend (data: TData, variables: TVariables, context: TContext?) -> Unit)? = null,
        onError: (suspend (error: Throwable, variables: TVariables, context: TContext?) -> Unit)? = null,
        onSettled: (suspend (data: TData?, error: Throwable?, variables: TVariables, context: TContext?) -> Unit)? = null,
    ) {
        val mutation = start()
        // Undispatched: `onMutate` runs at once, inside this call (D05).
        client.scope.launch(start = CoroutineStart.UNDISPATCHED) {
            val outcome = runCatching { mutation.execute(variables) }
            val error = outcome.exceptionOrNull()
            if (error is CancellationException) throw error
            if (!isLatest(mutation)) return@launch
            val context = mutation.state.value.context
            // D05: a throwing per-call hook is ignored; it never crashes through the scope.
            if (error == null) {
                @Suppress("UNCHECKED_CAST")
                val data = outcome.getOrNull() as TData
                runHook { onSuccess?.invoke(data, variables, context) }
                runHook { onSettled?.invoke(data, null, variables, context) }
            } else {
                runHook { onError?.invoke(error, variables, context) }
                runHook { onSettled?.invoke(null, error, variables, context) }
            }
        }
    }

    private suspend fun runHook(hook: suspend () -> Unit) {
        try {
            hook()
        } catch (e: Throwable) {
            currentCoroutineContext().ensureActive()
            if (e !is Exception) throw e
        }
    }

    /** Runs the mutation and returns its data, or throws its error. */
    public suspend fun mutateAsync(variables: TVariables): TData {
        val mutation = start()
        return client.scope.async(start = CoroutineStart.UNDISPATCHED) { mutation.execute(variables) }.await()
    }

    /** Back to `Idle`; clears data and error (B46). A running call continues but is no longer shown. */
    public fun reset() {
        val (m, isSubscribed) = synchronized(lock) {
            val prev = current
            prev?.removeListener(listener)
            current = null
            mutableState.value = MutationState()
            prev to subscribed
        }
        if (isSubscribed) m?.removeObserver(this)
    }
}

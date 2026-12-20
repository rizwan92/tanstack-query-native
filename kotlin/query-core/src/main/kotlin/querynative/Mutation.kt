package querynative

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.coroutines.cancellation.CancellationException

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
)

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
    /** Free-form metadata, readable as [Mutation.meta] and in the [MutationFunctionContext] (W2-06). */
    val meta: QueryMeta? = null,
    /** Performs the write. */
    val mutationFn: (suspend MutationFunctionContext.(variables: TVariables) -> TData)? = null,
) {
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

/** One mutation run in the client's mutation cache. */
public class Mutation<TData, TVariables, TContext> internal constructor(
    private val client: QueryClient,
    options: MutationOptions<TData, TVariables, TContext>,
    private val variables: TVariables,
    private val scopeTurn: CompletableDeferred<Unit>,
) {
    private val listeners = CopyOnWriteArrayList<() -> Unit>()
    private val mutableState: MutableStateFlow<MutationState<TData, TVariables, TContext>>
    private val done = CompletableDeferred<Unit>()

    /** Hooks are read when they run, so [setOptions] reaches a running mutation (D22). */
    @Volatile
    private var options: MutationOptions<TData, TVariables, TContext> = options
    private val scopeId: String? = options.scope

    /** Key from the options. */
    public val mutationKey: QueryKey? get() = options.mutationKey

    /** `meta` from the current options; [MutationObserver.setOptions] updates it while running (W2-06, D22). */
    public val meta: QueryMeta? get() = options.meta

    /** A fresh context, so hooks see the current options' meta. */
    private fun functionContext() = MutationFunctionContext(client, options.meta, options.mutationKey)

    /** Current state. */
    public val state: StateFlow<MutationState<TData, TVariables, TContext>>

    init {
        val networkMode = options.networkMode ?: NetworkMode.Online
        mutableState = MutableStateFlow(
            MutationState(
                status = MutationStatus.Pending,
                variables = variables,
                isPaused = !scopeTurn.isCompleted || !client.canStart(networkMode),
                submittedAt = client.clock.now(),
            ),
        )
        state = mutableState.asStateFlow()
    }

    /** New options for this run; the scope stays the one it was queued in (D22). */
    internal fun setOptions(newOptions: MutationOptions<TData, TVariables, TContext>) {
        options = newOptions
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

    private fun update(reducer: (MutationState<TData, TVariables, TContext>) -> MutationState<TData, TVariables, TContext>) {
        mutableState.update(reducer)
        listeners.forEach { it() }
        client.notifyChange()
    }

    /** Runs hooks and the function (B38–B43); returns the data or throws. */
    internal suspend fun execute(): TData {
        val start = options
        val networkMode = start.networkMode ?: NetworkMode.Online
        var context: TContext? = null
        try {
            start.onMutate?.let { onMutate ->
                context = onMutate(functionContext(), variables)
                update { it.copy(context = context) }
            }
            scopeTurn.await()
            if (client.canStart(networkMode)) update { it.copy(isPaused = false) }
            val fn = options.mutationFn ?: throw IllegalStateException("No mutationFn: pass one or use setMutationDefaults")
            val data = runWithRetry(
                clock = client.clock,
                retry = start.retry ?: RetryPolicy.Never,
                retryDelay = start.retryDelay ?: RetryDelay.Exponential,
                canStart = { client.canStart(networkMode) },
                // W2-08: retries also wait for focus. D33: resumePausedMutations() does not override the wait.
                canContinue = { client.canContinue(networkMode) },
                awaitContinue = { client.awaitContinue(networkMode) },
                onPause = { update { it.copy(isPaused = true) } },
                onContinue = { update { it.copy(isPaused = false) } },
                onFail = { count, error -> update { it.copy(failureCount = count, failureReason = error) } },
            ) { fn(functionContext(), variables) }
            options.onSuccess?.invoke(functionContext(), data, variables, context)
            options.onSettled?.invoke(functionContext(), data, null, variables, context)
            update {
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
                runErrorPathHook { options.onError?.invoke(functionContext(), e, variables, context) }
                runErrorPathHook { options.onSettled?.invoke(functionContext(), null, e, variables, context) }
            } finally {
                update { it.copy(status = MutationStatus.Error, error = e, isPaused = false) }
            }
            throw e
        } finally {
            client.finishMutation(this, scopeId, scopeTurn)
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
}

/**
 * Runs mutations and exposes the state of the latest call. [mutate] is fire-and-forget (errors only reported);
 * [mutateAsync] returns or throws. Mutations run in the client scope: leaving the caller does not cancel them.
 */
public class MutationObserver<TData, TVariables, TContext>(
    private val client: QueryClient,
    options: MutationOptions<TData, TVariables, TContext>,
) {
    private val lock = Any()
    private var options = options
    private var current: Mutation<TData, TVariables, TContext>? = null
    private val listener: () -> Unit = { sync() }
    private val mutableState = MutableStateFlow(MutationState<TData, TVariables, TContext>())

    /** State of the latest call; `Idle` before the first call and after [reset]. */
    public val state: StateFlow<MutationResult<TData, TVariables, TContext>> = mutableState.asStateFlow()

    /**
     * Replaces the options. The new hooks also apply to a mutation that is still running (D22). A new `mutationKey`
     * (both old and new set and different) resets this observer to `Idle`.
     */
    public fun setOptions(options: MutationOptions<TData, TVariables, TContext>) {
        val (previous, running) = synchronized(lock) {
            val prev = this.options
            this.options = options
            prev to current
        }
        val keyChanged = previous.mutationKey != null && options.mutationKey != null && previous.mutationKey != options.mutationKey
        if (keyChanged) {
            reset()
        } else {
            running?.setOptions(client.mergeMutationOptions(options))
        }
    }

    private fun sync() {
        synchronized(lock) {
            val m = current ?: return
            mutableState.value = m.state.value
        }
    }

    private fun start(variables: TVariables): Mutation<TData, TVariables, TContext> {
        val opts = synchronized(lock) { options }
        val mutation = client.buildMutation(opts, variables)
        synchronized(lock) {
            current?.removeListener(listener)
            current = mutation
            mutation.addListener(listener)
        }
        sync()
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
        val mutation = start(variables)
        // Undispatched: `onMutate` runs at once, inside this call (D05).
        client.scope.launch(start = CoroutineStart.UNDISPATCHED) {
            val outcome = runCatching { mutation.execute() }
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
        val mutation = start(variables)
        return client.scope.async(start = CoroutineStart.UNDISPATCHED) { mutation.execute() }.await()
    }

    /** Back to `Idle`; clears data and error (B46). A running call continues but is no longer shown. */
    public fun reset() {
        synchronized(lock) {
            current?.removeListener(listener)
            current = null
            mutableState.value = MutationState()
        }
    }
}

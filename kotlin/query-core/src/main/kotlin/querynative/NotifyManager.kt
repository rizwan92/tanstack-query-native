package querynative

/**
 * Batches notifications (W3-12, TanStack `notifyManager`). [schedule] delivers a notification through the
 * scheduler; inside [batch] it is queued and every queued notification is delivered once, after the outermost
 * block ends (also when it throws). Batches are per thread: a notification raised on another thread is not held back.
 *
 * The library delivers observer results (`QueryObserver.result`, `MutationObserver.state`) through the client's
 * notify manager and groups multi-query operations in a batch. Defaults are synchronous; replace the scheduler to
 * deliver on the main thread, or the notify functions to wrap delivery (tests).
 */
public class NotifyManager {
    private val depth = ThreadLocal.withInitial { 0 }
    private val queue = ThreadLocal.withInitial { ArrayList<() -> Unit>() }

    @Volatile
    private var notifyFn: (callback: () -> Unit) -> Unit = { it() }

    @Volatile
    private var batchNotifyFn: (callback: () -> Unit) -> Unit = { it() }

    @Volatile
    private var scheduler: (callback: () -> Unit) -> Unit = { it() }

    /** Runs [block]; notifications scheduled inside are delivered together after the outermost batch ends. */
    public fun <R> batch(block: () -> R): R {
        depth.set(depth.get() + 1)
        try {
            return block()
        } finally {
            val level = depth.get() - 1
            depth.set(level)
            if (level == 0) flush()
        }
    }

    /** Delivers [callback] now (through the scheduler and notify function), or queues it while in a [batch]. */
    public fun schedule(callback: () -> Unit) {
        if (depth.get() > 0) {
            queue.get() += callback
        } else {
            val notify = notifyFn
            scheduler { notify(callback) }
        }
    }

    private fun flush() {
        val pending = queue.get()
        if (pending.isEmpty()) return
        val callbacks = pending.toList()
        pending.clear()
        val notify = notifyFn
        val batchNotify = batchNotifyFn
        scheduler { batchNotify { callbacks.forEach { notify(it) } } }
    }

    /** [fn] wrapped so that every call is delivered through [schedule]. */
    public fun batchCalls(fn: () -> Unit): () -> Unit = { schedule(fn) }

    /** [fn] wrapped so that every call is delivered through [schedule] with its argument. */
    public fun <A> batchCalls(fn: (A) -> Unit): (A) -> Unit = { a -> schedule { fn(a) } }

    /** [fn] wrapped so that every call is delivered through [schedule] with its arguments. */
    public fun <A, B> batchCalls(fn: (A, B) -> Unit): (A, B) -> Unit = { a, b -> schedule { fn(a, b) } }

    /** Wraps the delivery of every single notification (default: call it). */
    public fun setNotifyFunction(fn: (callback: () -> Unit) -> Unit) {
        notifyFn = fn
    }

    /** Wraps the delivery of one flushed batch (default: call it). */
    public fun setBatchNotifyFunction(fn: (callback: () -> Unit) -> Unit) {
        batchNotifyFn = fn
    }

    /** Decides where and when deliveries run, e.g. `{ mainHandler.post(it) }` (default: at once, on this thread). */
    public fun setScheduler(scheduler: (callback: () -> Unit) -> Unit) {
        this.scheduler = scheduler
    }
}

/** The shared default [NotifyManager]; a [QueryClient] uses it unless given another one. */
public val notifyManager: NotifyManager = NotifyManager()

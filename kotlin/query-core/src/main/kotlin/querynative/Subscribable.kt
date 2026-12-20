package querynative

import kotlinx.coroutines.DisposableHandle
import java.util.concurrent.CopyOnWriteArraySet

/**
 * A set of listeners with first/last-listener hooks (W3-11, TanStack `Subscribable`). Base of the focus and online
 * managers and of both caches. Adding the same listener twice registers it once (D23). Thread safe.
 */
public abstract class Subscribable<TListener : Any> {
    private val listeners = CopyOnWriteArraySet<TListener>()

    /** Adds [listener]; [onSubscribe] runs on every call. Disposing the handle removes it and runs [onUnsubscribe]. */
    public fun subscribe(listener: TListener): DisposableHandle {
        listeners += listener
        onSubscribe()
        return DisposableHandle {
            listeners -= listener
            onUnsubscribe()
        }
    }

    /** True while at least one listener is subscribed. */
    public fun hasListeners(): Boolean = listeners.isNotEmpty()

    /** The listeners now subscribed, for subclasses that deliver events. */
    protected val currentListeners: Collection<TListener> get() = listeners

    /** Runs after every [subscribe]. */
    protected open fun onSubscribe() {}

    /** Runs after every unsubscribe; check [hasListeners] to know whether it was the last one. */
    protected open fun onUnsubscribe() {}
}

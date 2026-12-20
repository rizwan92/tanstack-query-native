package querynative

import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Source of time for the client: [now] in milliseconds and [sleep]. Tests inject a virtual clock. */
public interface QueryClock {
    /** Current time in milliseconds. */
    public fun now(): Long

    /** Suspends for [millis] milliseconds. */
    public suspend fun sleep(millis: Long)
}

/** The real clock: wall time and coroutine `delay`. */
public object SystemQueryClock : QueryClock {
    override fun now(): Long = System.currentTimeMillis()

    override suspend fun sleep(millis: Long) {
        delay(millis)
    }
}

/**
 * Sets up a platform event source for a manager (W3-11): receives the manager's setter and returns a cleanup (or
 * null). `focusManager.setEventListener { setFocused -> val l = { setFocused(true) }; register(l); { unregister(l) } }`.
 */
public typealias ManagerEventSetup = (setValue: (Boolean) -> Unit) -> (() -> Unit)?

/** An observable boolean with synchronous listeners and an event source; base of [FocusManager] and [OnlineManager]. */
public abstract class BooleanSignal internal constructor(initial: Boolean) : Subscribable<(Boolean) -> Unit>() {
    private val state = MutableStateFlow(initial)
    private val setupLock = Any()
    private var setup: ManagerEventSetup? = null
    private var installed = false
    private var cleanup: (() -> Unit)? = null

    /** The value as a flow. */
    public val flow: StateFlow<Boolean> = state.asStateFlow()

    /** Current value. */
    public val value: Boolean get() = state.value

    /** Sets the value; listeners run synchronously when it changes. */
    protected fun set(newValue: Boolean) {
        if (!state.compareAndSet(!newValue, newValue)) return
        currentListeners.forEach { it(newValue) }
    }

    /**
     * Replaces the event source (W3-11, TanStack `setEventListener`): the previous cleanup runs, then [setup] runs at
     * once. After the last listener leaves its cleanup runs; the next subscriber runs [setup] again.
     */
    public fun setEventListener(setup: ManagerEventSetup) {
        val previous = synchronized(setupLock) {
            this.setup = setup
            installed = false
            cleanup.also { cleanup = null }
        }
        previous?.invoke()
        install(setup)
    }

    private fun install(setup: ManagerEventSetup) {
        val newCleanup = setup { set(it) }
        val stale = synchronized(setupLock) {
            if (this.setup === setup && !installed) {
                installed = true
                cleanup = newCleanup
                false
            } else {
                true
            }
        }
        if (stale) newCleanup?.invoke()
    }

    override fun onSubscribe() {
        val toInstall = synchronized(setupLock) { setup.takeIf { !installed } }
        toInstall?.let(::install)
    }

    override fun onUnsubscribe() {
        if (hasListeners()) return
        val toClean = synchronized(setupLock) {
            if (!installed) return
            installed = false
            cleanup.also { cleanup = null }
        }
        toClean?.invoke()
    }
}

/** Whether the app is in the foreground. Core default: always focused. Adapters call [setFocused]. */
public open class FocusManager(initiallyFocused: Boolean = true) : BooleanSignal(initiallyFocused) {
    /** True while the app is focused. */
    public val isFocused: Boolean get() = value

    /** Reports a focus change. */
    public fun setFocused(focused: Boolean): Unit = set(focused)
}

/** Whether the device has network. Core default: always online. Adapters call [setOnline]. */
public open class OnlineManager(initiallyOnline: Boolean = true) : BooleanSignal(initiallyOnline) {
    /** True while the device is online. */
    public val isOnline: Boolean get() = value

    /** Reports a network change. */
    public fun setOnline(online: Boolean): Unit = set(online)
}

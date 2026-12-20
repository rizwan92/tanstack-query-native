package querynative

import kotlinx.coroutines.DisposableHandle
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.CopyOnWriteArraySet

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

/** An observable boolean with synchronous listeners; base of [FocusManager] and [OnlineManager]. */
public abstract class BooleanSignal internal constructor(initial: Boolean) {
    private val state = MutableStateFlow(initial)
    // D23: a set, so adding the same listener twice registers it once.
    private val listeners = CopyOnWriteArraySet<(Boolean) -> Unit>()

    /** The value as a flow. */
    public val flow: StateFlow<Boolean> = state.asStateFlow()

    /** Current value. */
    public val value: Boolean get() = state.value

    /** Sets the value; listeners run synchronously when it changes. */
    protected fun set(newValue: Boolean) {
        if (!state.compareAndSet(!newValue, newValue)) return
        listeners.forEach { it(newValue) }
    }

    /** Calls [listener] on every change until the returned handle is disposed. Adding the same listener again is a no-op (D23). */
    public fun addListener(listener: (Boolean) -> Unit): DisposableHandle {
        listeners += listener
        return DisposableHandle { listeners -= listener }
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

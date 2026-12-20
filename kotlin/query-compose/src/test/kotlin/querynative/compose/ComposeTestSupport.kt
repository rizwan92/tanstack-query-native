@file:OptIn(ExperimentalCoroutinesApi::class)

package querynative.compose

import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.test.junit4.ComposeContentTestRule
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import querynative.DefaultOptions
import querynative.FocusManager
import querynative.MutationCache
import querynative.NotifyManager
import querynative.OnlineManager
import querynative.QueryCache
import querynative.QueryClient
import querynative.QueryClock

/**
 * Virtual time for adapter tests. The client's fetches and timers run on a [StandardTestDispatcher]; Compose runs on
 * the Robolectric main looper. [advance] moves virtual time, runs what is due, then lets Compose settle.
 */
class TestEnv(private val rule: ComposeContentTestRule) {
    val scheduler = TestCoroutineScheduler()
    val dispatcher = StandardTestDispatcher(scheduler)
    val focus = FocusManager()
    val online = OnlineManager()

    val clock = object : QueryClock {
        override fun now(): Long = START + scheduler.currentTime
        override suspend fun sleep(millis: Long) = delay(millis)
    }

    fun client(
        defaults: DefaultOptions = DefaultOptions(),
        queryCache: QueryCache = QueryCache(),
        mutationCache: MutationCache = MutationCache(),
        errorHandler: (Throwable) -> Unit = {},
    ): QueryClient = QueryClient(
        defaultOptions = defaults,
        clock = clock,
        focusManager = focus,
        onlineManager = online,
        scope = CoroutineScope(SupervisorJob() + dispatcher),
        errorHandler = errorHandler,
        queryCache = queryCache,
        mutationCache = mutationCache,
        notifyManager = NotifyManager(),
    )

    /** Runs everything due now, then lets Compose recompose and run its effects (which may queue more work). */
    fun settle() {
        repeat(MAX_ROUNDS) {
            rule.waitForIdle()
            scheduler.runCurrent()
        }
        rule.waitForIdle()
    }

    /**
     * Advances virtual time by [ms] in steps of [step] ms (default 1 ms, coarser for long spans), letting Compose
     * render after every step, so each intermediate state is seen as a separate frame.
     */
    fun advance(ms: Long, step: Long = maxOf(1L, ms / MAX_STEPS)) {
        settle()
        var left = ms
        while (left > 0) {
            val s = minOf(step, left)
            scheduler.advanceTimeBy(s)
            scheduler.runCurrent()
            settle()
            left -= s
        }
    }

    companion object {
        const val START = 1_000_000L
        private const val MAX_ROUNDS = 3
        private const val MAX_STEPS = 2_000L
    }
}

/** Records the value on every composition that commits (one entry per render, like TanStack's `states` array). */
@Composable
fun <T> Record(into: MutableList<T>, value: T) {
    SideEffect { into += value }
}

/** A fake server: counts calls; each call takes [latency] ms and returns "<prefix><call number>". */
class FakeApi(private val prefix: String = "v", private val latency: Long = 10) {
    var calls = 0
        private set

    suspend fun get(): String {
        val n = ++calls
        delay(latency)
        return "$prefix$n"
    }
}

class Boom(message: String = "boom") : Exception(message)

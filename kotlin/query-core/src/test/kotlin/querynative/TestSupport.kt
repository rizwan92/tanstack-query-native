@file:OptIn(ExperimentalCoroutinesApi::class)

package querynative

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent

/** Virtual time from the test scheduler, offset so that real writes never happen at time 0. */
class TestClock(private val scheduler: TestCoroutineScheduler) : QueryClock {
    override fun now(): Long = START + scheduler.currentTime
    override suspend fun sleep(millis: Long) = delay(millis)

    companion object {
        const val START = 1_000_000L
    }
}

fun TestScope.testClient(
    defaults: DefaultOptions = DefaultOptions(),
    focus: FocusManager = FocusManager(),
    online: OnlineManager = OnlineManager(),
    errorHandler: (Throwable) -> Unit = {},
    queryCache: QueryCache = QueryCache(),
    mutationCache: MutationCache = MutationCache(),
    notify: NotifyManager = NotifyManager(),
): QueryClient = QueryClient(
    defaultOptions = defaults,
    clock = TestClock(testScheduler),
    focusManager = focus,
    onlineManager = online,
    scope = CoroutineScope(backgroundScope.coroutineContext + SupervisorJob(backgroundScope.coroutineContext.job)),
    errorHandler = errorHandler,
    queryCache = queryCache,
    mutationCache = mutationCache,
    notifyManager = notify,
)

/** Advances virtual time by [ms] and runs everything due at the new time. */
fun TestScope.advance(ms: Long) {
    advanceTimeBy(ms)
    runCurrent()
}

/** Records every emission of [flow] until the test ends. */
fun <T> TestScope.record(flow: Flow<T>): List<T> {
    val values = mutableListOf<T>()
    backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { flow.collect { values += it } }
    return values
}

/** A fake server: counts calls; each call takes [latency] ms and returns "<prefix><call number>". */
class FakeApi(private val prefix: String = "v", private val latency: Long = 100) {
    var calls = 0
        private set

    suspend fun get(): String {
        val n = ++calls
        delay(latency)
        return "$prefix$n"
    }
}

class Boom(message: String = "boom") : Exception(message)

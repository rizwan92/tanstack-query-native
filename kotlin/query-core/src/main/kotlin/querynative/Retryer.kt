package querynative

import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.isActive
import kotlin.coroutines.cancellation.CancellationException

/**
 * Runs [block] with retries (SPEC B07) and network pauses (B18, B43), shared by queries and mutations.
 * Before every attempt, if [canRun] is false it calls [onPause], waits in [awaitContinue], then calls [onContinue].
 * [mayRetry] is checked after a failure and again after the retry delay: false ends the run with that failure (D20).
 */
internal suspend fun <T> runWithRetry(
    clock: QueryClock,
    retry: RetryPolicy,
    retryDelay: RetryDelay,
    canRun: () -> Boolean,
    awaitContinue: suspend () -> Unit,
    onPause: () -> Unit,
    onContinue: () -> Unit,
    onFail: (failureCount: Int, error: Throwable) -> Unit,
    mayRetry: () -> Boolean = { true },
    block: suspend () -> T,
): T {
    var failures = 0
    while (true) {
        if (!canRun()) {
            onPause()
            awaitContinue()
            onContinue()
        }
        try {
            return block()
        } catch (e: Throwable) {
            // Our own cancellation ends the run; a CancellationException thrown by the function itself
            // (for example a timeout) while we are still active is an ordinary failure.
            if (e is CancellationException && !currentCoroutineContext().isActive) throw e
            val again = e !is MissingQueryFunctionException && retry.shouldRetry(failures, e)
            failures++
            onFail(failures, e)
            if (!again || !mayRetry()) throw e
            clock.sleep(retryDelay.delayFor(failures - 1, e).inWholeMilliseconds)
            if (!mayRetry()) throw e
        }
    }
}

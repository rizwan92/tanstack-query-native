package querynative

import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.isActive
import kotlin.coroutines.cancellation.CancellationException

/**
 * Runs [block] with retries (SPEC B07) and pauses (B18, B43, W2-07, W2-08), shared by queries and mutations.
 * The first attempt waits while [canStart] is false; every retry waits while [canContinue] is false. A wait calls
 * [onPause], suspends in [awaitContinue], then calls [onContinue].
 * [mayRetry] is checked after a failure and again after the retry delay: false ends the run with that failure (D20),
 * so a stopped or cancelled retry never pauses.
 */
internal suspend fun <T> runWithRetry(
    clock: QueryClock,
    retry: RetryPolicy,
    retryDelay: RetryDelay,
    canStart: () -> Boolean,
    canContinue: () -> Boolean,
    awaitContinue: suspend () -> Unit,
    onPause: () -> Unit,
    onContinue: () -> Unit,
    onFail: (failureCount: Int, error: Throwable) -> Unit,
    mayRetry: () -> Boolean = { true },
    block: suspend () -> T,
): T {
    var failures = 0
    while (true) {
        if (!(if (failures == 0) canStart() else canContinue())) {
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
            // A computed negative delay counts as no delay (W2-15 rejects only fixed negative delays).
            clock.sleep(retryDelay.delayFor(failures - 1, e).inWholeMilliseconds.coerceAtLeast(0))
            if (!mayRetry()) throw e
        }
    }
}

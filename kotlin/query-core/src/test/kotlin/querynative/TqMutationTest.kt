package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds

/** Ports of TanStack `mutation.test.tsx` (commit 40991b1). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqMutationTest {

    @Test
    fun TQ_mutation_1_nullVariablesArePassedThrough() = runTest {
        val client = testClient()
        var called = false
        var variables: String? = "unset"
        client.mutation(MutationOptions<String?, String?, Unit> { v -> called = true; variables = v; v }).mutate(null)
        runCurrent()
        assertTrue(called)
        assertNull(variables)
    }

    @Test
    fun TQ_mutation_3_successStateSequence() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, String>(onMutate = { it }) { delay(10); it })
        assertEquals(MutationState(), observer.state.value)
        assertEquals(0L, observer.state.value.submittedAt)
        val states = record(observer.state)
        observer.mutate("todo")
        runCurrent()
        advance(10)
        val seen = states.drop(1)
        assertEquals(3, seen.size)
        with(seen[0]) {
            assertEquals(MutationStatus.Pending, status)
            assertEquals("todo", variables)
            assertNull(context)
            assertFalse(isPaused)
            assertTrue(submittedAt > 0)
        }
        with(seen[1]) {
            assertEquals(MutationStatus.Pending, status)
            assertEquals("todo", context)
            assertNull(data)
        }
        with(seen[2]) {
            assertEquals(MutationStatus.Success, status)
            assertEquals("todo", data)
            assertEquals("todo", context)
            assertNull(error)
            assertEquals(0, failureCount)
            assertNull(failureReason)
        }
    }

    @Test
    fun TQ_mutation_4_errorStateSequenceWithRetry() = runTest {
        val client = testClient()
        val observer = client.mutation(
            MutationOptions<String, String, String>(
                onMutate = { it },
                retry = RetryPolicy.times(1),
                retryDelay = RetryDelay.fixed(10.milliseconds),
            ) { delay(20); throw Boom("err") },
        )
        val states = record(observer.state)
        observer.mutate("todo")
        runCurrent()
        advance(20)
        advance(30)
        // D01 also writes the last failure while still pending, one state TanStack folds into the error state.
        val seen = states.drop(1).filterNot { it.isPending && it.failureCount == 2 }
        assertEquals(4, seen.size)
        assertEquals(listOf(null, "todo", "todo", "todo"), seen.map { it.context })
        assertEquals(listOf(0, 0, 1, 2), seen.map { it.failureCount })
        assertEquals(listOf(null, null, "err", "err"), seen.map { it.failureReason?.message })
        assertEquals(
            listOf(MutationStatus.Pending, MutationStatus.Pending, MutationStatus.Pending, MutationStatus.Error),
            seen.map { it.status },
        )
        assertEquals("err", seen.last().error?.message)
        assertTrue(seen.none { it.isPaused })
    }

    @Test
    fun TQ_mutation_10_runningMutationSeesUpdatedOptions() = runTest {
        val client = testClient()
        val calls = mutableListOf<Int>()
        val observer = client.mutation(MutationOptions<String, Unit, Unit>(onSuccess = { _, _, _ -> calls += 1 }) { delay(100); "update" })
        observer.mutate(Unit)
        observer.setOptions(MutationOptions(onSuccess = { _, _, _ -> calls += 2 }) { delay(100); "update" })
        advance(100)
        assertEquals(listOf(2), calls)
    }

    private fun scoped(log: MutableList<String>, name: String, scope: String, networkMode: NetworkMode? = null) =
        MutationOptions<String, String, Unit>(scope = scope, networkMode = networkMode, mutationKey = queryKeyOf(name)) {
            log += "start-$name"
            delay(10)
            log += "finish-$name"
            name
        }

    @Test
    fun TQ_mutation_13_nextScopedMutationStartsWhileUnfocused() = runTest {
        val client = testClient(focus = FocusManager(initiallyFocused = false))
        val log = mutableListOf<String>()
        client.mutation(scoped(log, "A", "scope", NetworkMode.Always)).mutate("vars1")
        val b = client.mutation(scoped(log, "B", "scope", NetworkMode.Always))
        b.mutate("vars2")
        advance(20)
        assertEquals(listOf("start-A", "finish-A", "start-B", "finish-B"), log)
        assertTrue(b.state.value.isSuccess)
        assertFalse(b.state.value.isPaused)
    }

    @Test
    fun TQ_mutation_14_nextScopedMutationWaitsWhileOffline() = runTest {
        val online = OnlineManager()
        val client = testClient(online = online)
        val log = mutableListOf<String>()
        client.mutation(scoped(log, "A", "scope")).mutate("vars1")
        val b = client.mutation(scoped(log, "B", "scope"))
        b.mutate("vars2")
        runCurrent()
        assertEquals(listOf("start-A"), log)
        online.setOnline(false)
        advance(10)
        assertEquals(listOf("start-A", "finish-A"), log)
        assertEquals(MutationStatus.Pending, b.state.value.status)
        assertTrue(b.state.value.isPaused)
        online.setOnline(true)
        advance(10)
        assertEquals(listOf("start-A", "finish-A", "start-B", "finish-B"), log)
    }

    @Test
    fun TQ_mutation_15_resumeDoesNotStartAQueuedScopedMutationEarly() = runTest {
        val client = testClient()
        val log = mutableListOf<String>()
        client.mutation(scoped(log, "A", "scope")).mutate("vars1")
        val b = client.mutation(scoped(log, "B", "scope"))
        b.mutate("vars2")
        runCurrent()
        assertEquals(listOf("start-A"), log)
        assertTrue(b.state.value.isPaused)
        client.resumePausedMutations()
        runCurrent()
        assertEquals(listOf("start-A"), log)
        advance(20)
        assertEquals(listOf("start-A", "finish-A", "start-B", "finish-B"), log)
    }

    @Test
    fun TQ_mutation_16_queuedMutationStaysPausedWhenItsOnMutateEndsEarly() = runTest {
        val client = testClient()
        client.mutation(MutationOptions<String, String, Unit>(scope = "scope") { delay(20); "a" }).mutate("vars1")
        val second = client.mutation(MutationOptions<String, String, Unit>(scope = "scope", onMutate = { delay(10) }) { delay(10); "b" })
        val paused = mutableListOf<Boolean>()
        val states = record(second.state)
        second.mutate("vars2")
        assertTrue(second.state.value.isPaused)
        advance(15)
        paused += states.filter { it.variables == "vars2" }.map { it.isPaused }
        assertTrue(paused.isNotEmpty())
        assertFalse(false in paused)
    }

    @Test
    fun TQ_mutation_17_mutationUnpausesWhenOnlineAgainDuringOnMutate() = runTest {
        val online = OnlineManager(initiallyOnline = false)
        val client = testClient(online = online)
        var calls = 0
        val observer = client.mutation(MutationOptions<String, String, Unit>(onMutate = { delay(10) }) { calls++; delay(20); "data" })
        observer.mutate("vars")
        assertEquals(MutationStatus.Pending, observer.state.value.status)
        assertTrue(observer.state.value.isPaused)
        online.setOnline(true)
        advance(20)
        assertEquals(1, calls)
        assertEquals(MutationStatus.Pending, observer.state.value.status)
        assertFalse(observer.state.value.isPaused)
        advance(10)
        assertTrue(observer.state.value.isSuccess)
    }

    /**
     * TanStack's exact interleaving at one instant (microtask order) is not part of the contract; we check what it
     * shows: scopes run in parallel, each scope in call order.
     */
    @Test
    fun TQ_mutation_19_scopesRunInParallelSerialWithinAScope() = runTest {
        val client = testClient()
        val log = mutableListOf<String>()
        client.mutation(scoped(log, "A1", "1")).mutate("vars1")
        client.mutation(scoped(log, "B1", "1")).mutate("vars2")
        client.mutation(scoped(log, "A2", "2")).mutate("vars1")
        client.mutation(scoped(log, "B2", "2")).mutate("vars2")
        advance(20)
        assertEquals(8, log.size)
        assertEquals(listOf("start-A1", "start-A2"), log.take(2))
        for (scope in listOf("1", "2")) {
            assertEquals(listOf("start-A$scope", "finish-A$scope", "start-B$scope", "finish-B$scope"), log.filter { it.endsWith(scope) })
        }
    }

    @Test
    fun TQ_mutation_26_throwingOptionOnSuccessRunsOnError() = runTest {
        val client = testClient()
        val results = mutableListOf<String>()
        val newMutationError = Boom("mutation-error")
        val observer = client.mutation(
            MutationOptions<String, String, String>(
                mutationKey = queryKeyOf("m"),
                onMutate = { results += "onMutate-async"; delay(10); "backup" },
                onSuccess = { _, _, _ -> results += "onSuccess-async-start"; delay(10); throw newMutationError },
                onError = { _, _, _ -> results += "onError-async-start"; delay(10); results += "onError-async-end" },
                onSettled = { _, _, _, _ -> results += "onSettled-promise" },
            ) { "success" },
        )
        val outcome = async { runCatching { observer.mutateAsync("vars") } }
        advance(30)
        assertEquals(
            listOf("onMutate-async", "onSuccess-async-start", "onError-async-start", "onError-async-end", "onSettled-promise"),
            results,
        )
        // Coroutines may copy an exception across await (stack-trace recovery), so compare type and message.
        assertEquals(newMutationError.message, (outcome.await().exceptionOrNull() as Boom).message)
        assertSame(newMutationError, observer.state.value.error)
    }

    @Test
    fun TQ_mutation_28_throwingOptionOnSettledRunsOnErrorAndOnSettledAgain() = runTest {
        val reported = mutableListOf<Throwable>()
        val client = testClient(errorHandler = { reported += it })
        val results = mutableListOf<String>()
        val newMutationError = Boom("mutation-error")
        val observer = client.mutation(
            MutationOptions<String, String, String>(
                mutationKey = queryKeyOf("m"),
                onMutate = { results += "onMutate-async"; delay(10); "backup" },
                onSuccess = { _, _, _ -> results += "onSuccess-async-start"; delay(10); results += "onSuccess-async-end" },
                onError = { _, _, _ -> results += "onError-async-start"; delay(10); results += "onError-async-end" },
                onSettled = { _, _, _, _ -> results += "onSettled-async-promise"; delay(10); throw newMutationError },
            ) { "success" },
        )
        val outcome = async { runCatching { observer.mutateAsync("vars") } }
        advance(50)
        assertEquals(
            listOf(
                "onMutate-async", "onSuccess-async-start", "onSuccess-async-end", "onSettled-async-promise",
                "onError-async-start", "onError-async-end", "onSettled-async-promise",
            ),
            results,
        )
        assertEquals(listOf<Throwable>(newMutationError), reported)
        // Coroutines may copy an exception across await (stack-trace recovery), so compare type and message.
        assertEquals(newMutationError.message, (outcome.await().exceptionOrNull() as Boom).message)
        assertSame(newMutationError, observer.state.value.error)
    }

    @Test
    fun TQ_mutation_33_settledMutationIsNotRunAgainOnResume() = runTest {
        val client = testClient()
        var calls = 0
        val observer = client.mutation(MutationOptions<String, Unit, Unit> { calls++; delay(10); "data" })
        observer.mutate(Unit)
        advance(10)
        assertTrue(observer.state.value.isSuccess)
        assertEquals(1, calls)
        client.resumePausedMutations()
        advance(10)
        assertEquals(1, calls)
        assertTrue(observer.state.value.isSuccess)
    }

    // ---- Wave 2 ----

    @Test
    fun TQ_mutation_11_retryWaitsWhileUnfocused() = runTest {
        val focus = FocusManager()
        val client = testClient(focus = focus)
        focus.setFocused(false)
        var count = 0
        val observer = client.mutation(
            MutationOptions<String, String, Unit>(
                mutationKey = queryKeyOf("m"),
                networkMode = NetworkMode.Always,
                retry = RetryPolicy.times(1),
                retryDelay = RetryDelay.fixed(10.milliseconds),
            ) { count++; throw Boom("error") },
        )
        observer.mutate("vars")
        advance(10)
        assertEquals(1, count)
        assertTrue(observer.state.value.isPaused)
        client.resumePausedMutations()
        advance(0)
        assertEquals(1, count)
        focus.setFocused(true)
        advance(0)
        assertEquals(2, count)
    }

    // ---- Wave 3: mutation cache callbacks and gcTime ----

    @Test
    fun TQ_mutation_6_addingAnObserverTwiceNotifiesOnce() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<Unit, Unit, Unit>())
        val mutation = client.mutationCache.build(MutationOptions<Unit, Unit, Unit>())
        val events = mutableListOf<MutationCacheEvent>()
        client.mutationCache.subscribe { events += it }
        mutation.addObserver(observer)
        mutation.addObserver(observer)
        assertEquals(listOf<MutationCacheEvent>(MutationCacheEvent.ObserverAdded(mutation, observer)), events)
    }

    @Test
    fun TQ_mutation_25_throwingCacheOnSuccessRunsTheErrorPath() = runTest {
        val newError = Boom("mutation-error")
        val client = testClient(mutationCache = MutationCache(onSuccess = { _, _, _, _ -> throw newError }))
        val results = mutableListOf<String>()
        val error = assertFailsWith<Boom> {
            client.mutation(
                MutationOptions<String, String, String>(
                    mutationKey = queryKeyOf("m", 25),
                    onMutate = { results += "onMutate-async"; delay(10); "backup" },
                    onSuccess = { _, _, _ -> results += "onSuccess-async-start"; delay(10); throw newError },
                    onError = { _, _, _ -> results += "onError-async-start"; delay(10); results += "onError-async-end" },
                    onSettled = { _, _, _, _ -> results += "onSettled-promise" },
                ) { "success" },
            ).mutateAsync("vars")
        }
        assertEquals(listOf("onMutate-async", "onError-async-start", "onError-async-end", "onSettled-promise"), results)
        // Coroutines may copy an exception across await (stack-trace recovery), so compare the message.
        assertEquals(newError.message, error.message)
    }

    @Test
    fun TQ_mutation_27_throwingCacheOnSettledRunsTheErrorPathAndOnSettledAgain() = runTest {
        val newError = Boom("mutation-error")
        val results = mutableListOf<String>()
        val reported = mutableListOf<Throwable>()
        val client = testClient(
            errorHandler = { reported += it },
            mutationCache = MutationCache(onSettled = { _, _, _, _, _ -> results += "global-onSettled"; delay(10); throw newError }),
        )
        val error = assertFailsWith<Boom> {
            client.mutation(
                MutationOptions<String, String, String>(
                    mutationKey = queryKeyOf("m", 27),
                    onMutate = { results += "onMutate-async"; delay(10); "backup" },
                    onSuccess = { _, _, _ -> results += "onSuccess-async-start"; delay(10); results += "onSuccess-async-end" },
                    onError = { _, _, _ -> results += "onError-async-start"; delay(10); results += "onError-async-end" },
                    onSettled = { _, _, _, _ -> results += "local-onSettled" },
                ) { "success" },
            ).mutateAsync("vars")
        }
        assertEquals(
            listOf(
                "onMutate-async", "onSuccess-async-start", "onSuccess-async-end", "global-onSettled",
                "onError-async-start", "onError-async-end", "global-onSettled", "local-onSettled",
            ),
            results,
        )
        assertEquals(listOf<Throwable>(newError), reported) // the second throw is reported (D21)
        // Coroutines may copy an exception across await (stack-trace recovery), so compare the message.
        assertEquals(newError.message, error.message)
    }

    @Test
    fun TQ_mutation_29_throwingErrorPathHooksAreAllReported() = runTest {
        val globalErrorError = Boom("global-error-error")
        val globalSettledError = Boom("global-settled-error")
        val newMutationError = Boom("mutation-error")
        val newErrorError = Boom("error-error")
        val newSettledError = Boom("settled-error")
        val results = mutableListOf<String>()
        val reported = mutableListOf<Throwable>()
        val client = testClient(
            errorHandler = { reported += it },
            mutationCache = MutationCache(
                onError = { _, _, _, _ -> throw globalErrorError },
                onSettled = { _, _, _, _, _ -> throw globalSettledError },
            ),
        )
        val error = assertFailsWith<Boom> {
            client.mutation(
                MutationOptions<String, String, String>(
                    mutationKey = queryKeyOf("m", 29),
                    onMutate = { results += "onMutate-async"; delay(10); throw newMutationError },
                    onSuccess = { _, _, _ -> results += "onSuccess-async-start" },
                    onError = { _, _, _ -> results += "onError-async-start"; delay(10); throw newErrorError },
                    onSettled = { _, _, _, _ -> results += "onSettled-promise"; delay(10); throw newSettledError },
                ) { "success" },
            ).mutateAsync("vars")
        }
        assertEquals(listOf("onMutate-async", "onError-async-start", "onSettled-promise"), results)
        // Coroutines may copy an exception across await (stack-trace recovery), so compare the message.
        assertEquals(newMutationError.message, error.message)
        assertEquals(listOf<Throwable>(globalErrorError, newErrorError, globalSettledError, newSettledError), reported)
    }

    @Test
    fun TQ_mutation_30_mutationStaysWhileAnotherObserverRemains() = runTest {
        val client = testClient()
        val observer1 = client.mutation(MutationOptions<String, Unit, Unit>(gcTime = 10.milliseconds) { delay(10); "data" })
        observer1.subscribe()
        observer1.mutate(Unit)
        advance(10)
        assertEquals(1, client.mutationCache.getAll().size)
        val mutation = client.mutationCache.getAll().single()
        val observer2 = client.mutation(MutationOptions<String, Unit, Unit>(gcTime = 10.milliseconds) { delay(10); "data" })
        mutation.addObserver(observer2)
        observer1.unsubscribe()
        advance(10)
        assertEquals(1, client.mutationCache.getAll().size)
    }
}

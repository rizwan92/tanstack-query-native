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
import kotlin.test.assertTrue
import kotlin.time.Duration

/** SPEC §7, B38–B46. */
@OptIn(ExperimentalCoroutinesApi::class)
class MutationTest {

    @Test
    fun B38_hooksRunInOrderWithContext() = runTest {
        val client = testClient()
        val log = mutableListOf<String>()
        var fail = false
        val observer = client.mutation(
            MutationOptions<String, Int, String>(
                onMutate = { v -> log += "onMutate $v"; "ctx$v" },
                onSuccess = { d, v, c -> log += "opt.onSuccess $d $v $c" },
                onError = { e, v, c -> log += "opt.onError ${e.message} $v $c" },
                onSettled = { d, e, v, c -> log += "opt.onSettled $d ${e?.message} $v $c" },
            ) { v -> log += "fn $v"; if (fail) throw Boom() else "data$v" },
        )
        observer.mutate(
            1,
            onSuccess = { d, v, c -> log += "call.onSuccess $d $v $c" },
            onSettled = { d, e, v, c -> log += "call.onSettled $d ${e?.message} $v $c" },
        )
        runCurrent()
        assertEquals(
            listOf(
                "onMutate 1", "fn 1", "opt.onSuccess data1 1 ctx1", "opt.onSettled data1 null 1 ctx1",
                "call.onSuccess data1 1 ctx1", "call.onSettled data1 null 1 ctx1",
            ),
            log,
        )
        assertEquals("ctx1", observer.state.value.context)

        log.clear()
        fail = true
        observer.mutate(2, onError = { e, v, c -> log += "call.onError ${e.message} $v $c" })
        runCurrent()
        assertEquals(
            listOf("onMutate 2", "fn 2", "opt.onError boom 2 ctx2", "opt.onSettled null boom 2 ctx2", "call.onError boom 2 ctx2"),
            log,
        )
        assertTrue(observer.state.value.isError)
    }

    @Test
    fun B39_optimisticUpdateAndRollback() = runTest {
        val client = testClient()
        val key = queryKeyOf("todos")
        val list = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Infinite) { listOf("a") })
        list.subscribe()
        runCurrent()
        val seen = record(list.result)

        val add = client.mutation(
            MutationOptions<Unit, String, List<String>>(
                onMutate = { todo ->
                    client.cancelQueries(key)
                    val previous = client.getQueryData<List<String>>(key).orEmpty()
                    client.setQueryData<List<String>>(key) { old -> old.orEmpty() + todo }
                    previous
                },
                onError = { _, _, previous -> client.setQueryData<List<String>>(key) { previous } },
            ) { delay(100); throw Boom("server said no") },
        )
        add.mutate("b")
        runCurrent()
        assertEquals(listOf("a", "b"), list.result.value.data)
        advance(100)
        assertEquals(listOf("a"), list.result.value.data)
        assertEquals(listOf(listOf("a"), listOf("a", "b"), listOf("a")), seen.map { it.data })
        assertEquals("server said no", add.state.value.error?.message)
    }

    @Test
    fun B40_awaitedInvalidationDelaysSuccess() = runTest {
        val client = testClient()
        val key = queryKeyOf("todos")
        val api = FakeApi()
        val list = QueryObserver(client, QueryOptions(key, staleTime = StaleTime.Infinite) { api.get() })
        list.subscribe()
        advance(100)

        val add = client.mutation(
            MutationOptions<String, String, Unit>(onSuccess = { _, _, _ -> client.invalidateQueries(key) }) { "saved" },
        )
        add.mutate("x")
        runCurrent()
        assertTrue(add.state.value.isPending)
        assertTrue(list.result.value.isFetching)
        advance(100)
        assertTrue(add.state.value.isSuccess)
        assertEquals("v2", list.result.value.data)
    }

    @Test
    fun B41_mutationsAreNotDeduplicated() = runTest {
        val client = testClient()
        var calls = 0
        val observer = client.mutation(MutationOptions<Int, Unit, Unit> { ++calls })
        observer.mutate(Unit)
        observer.mutate(Unit)
        runCurrent()
        assertEquals(2, calls)
    }

    @Test
    fun B42_sameScopeRunsOneAtATimeInCallOrder() = runTest {
        val client = testClient()
        val log = mutableListOf<String>()
        fun options(scope: String?) = MutationOptions<String, String, Unit>(scope = scope) { v ->
            log += "start $v"
            delay(100)
            log += "end $v"
            v
        }
        val first = client.mutation(options("todos"))
        val second = client.mutation(options("todos"))
        first.mutate("1")
        second.mutate("2")
        runCurrent()
        assertTrue(second.state.value.isPaused)
        assertTrue(second.state.value.isPending)
        assertFalse(first.state.value.isPaused)
        advance(100)
        assertFalse(second.state.value.isPaused)
        advance(100)
        assertEquals(listOf("start 1", "end 1", "start 2", "end 2"), log)

        log.clear()
        client.mutation(options(null)).mutate("a")
        client.mutation(options(null)).mutate("b")
        advance(100)
        assertEquals(listOf("start a", "start b", "end a", "end b"), log)
    }

    @Test
    fun B43_offlineMutationsWaitAndResume() = runTest {
        val online = OnlineManager(initiallyOnline = false)
        val client = testClient(online = online)
        var calls = 0
        val observer = client.mutation(MutationOptions<Int, Unit, Unit> { ++calls })
        observer.mutate(Unit)
        advance(1000)
        assertEquals(0, calls)
        assertTrue(observer.state.value.isPaused)
        assertEquals(MutationStatus.Pending, observer.state.value.status)
        online.setOnline(true)
        runCurrent()
        assertEquals(1, calls)
        assertTrue(observer.state.value.isSuccess)
        assertFalse(observer.state.value.isPaused)

        // D33: resumePausedMutations() while offline leaves the mutation paused; reconnect runs it.
        online.setOnline(false)
        observer.mutate(Unit)
        runCurrent()
        assertTrue(observer.state.value.isPaused)
        client.resumePausedMutations()
        runCurrent()
        assertEquals(1, calls)
        assertTrue(observer.state.value.isPaused)
        online.setOnline(true)
        client.resumePausedMutations()
        runCurrent()
        assertEquals(2, calls)
        assertTrue(observer.state.value.isSuccess)
    }

    @Test
    fun B44_perCallCallbacksOnlyForTheLatestCall() = runTest {
        val client = testClient()
        val optionHook = mutableListOf<String>()
        val callHook = mutableListOf<String>()
        val observer = client.mutation(
            MutationOptions<String, String, Unit>(onSuccess = { d, _, _ -> optionHook += d }) { v -> delay(100); v },
        )
        observer.mutate("a", onSuccess = { d, _, _ -> callHook += d })
        observer.mutate("b", onSuccess = { d, _, _ -> callHook += d })
        advance(100)
        assertEquals(listOf("a", "b"), optionHook)
        assertEquals(listOf("b"), callHook)
        assertEquals("b", observer.state.value.data)
    }

    @Test
    fun B45_mutationDefaultsByKeyPrefix() = runTest {
        val client = testClient()
        client.setMutationDefaults(
            queryKeyOf("todos"),
            MutationOptions<String, String, Unit>(mutationFn = { v -> "default $v" }),
        )
        val observer = client.mutation(MutationOptions<String, String, Unit>(mutationKey = queryKeyOf("todos", "add")))
        assertEquals("default x", observer.mutateAsync("x"))

        val overridden = client.mutation(
            MutationOptions<String, String, Unit>(mutationKey = queryKeyOf("todos", "add")) { v -> "own $v" },
        )
        assertEquals("own y", overridden.mutateAsync("y"))

        val unrelated = client.mutation(MutationOptions<String, String, Unit>(mutationKey = queryKeyOf("users")))
        assertFailsWith<IllegalStateException> { unrelated.mutateAsync("z") }
    }

    @Test
    fun B46_resetReturnsToIdle() = runTest {
        val client = testClient()
        val observer = client.mutation(MutationOptions<String, String, Unit> { v -> if (v == "bad") throw Boom() else v })
        assertEquals("ok", observer.mutateAsync("ok"))
        assertTrue(observer.state.value.isSuccess)
        observer.reset()
        with(observer.state.value) {
            assertTrue(isIdle)
            assertNull(data)
            assertNull(error)
            assertNull(variables)
        }
        val failed = async { runCatching { observer.mutateAsync("bad") } }
        runCurrent()
        assertTrue(failed.await().isFailure)
        assertTrue(observer.state.value.isError)
        observer.reset()
        assertTrue(observer.state.value.isIdle)
        assertNull(observer.state.value.error)
    }
}

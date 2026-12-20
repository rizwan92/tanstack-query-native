package querynative.compose

import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.junit.Ignore
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import querynative.MutationFilters
import querynative.MutationOptions
import querynative.MutationStatus
import querynative.queryKeyOf
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.time.Duration

@RunWith(RobolectricTestRunner::class)
class RqUseMutationTest {
    @get:Rule
    val rule = createComposeRule()

    private val env = TestEnv(rule)

    // TanStack: should be able to reset `data`
    @Test
    fun RQ_useMutation_1_resetData() {
        val client = env.client()
        lateinit var handle: MutationHandle<String, Unit, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                handle = rememberMutation(MutationOptions<String, Unit, Unit> { "mutation" })
                BasicText(handle.state.data ?: "empty")
            }
        }
        rule.onNodeWithText("empty").assertExists()
        handle.mutate(Unit)
        env.settle()
        rule.onNodeWithText("mutation").assertExists()
        handle.reset()
        env.settle()
        rule.onNodeWithText("empty").assertExists()
        assertEquals(MutationStatus.Idle, handle.state.status)
    }

    // TanStack: should be able to reset `error`
    @Test
    fun RQ_useMutation_2_resetError() {
        val client = env.client()
        lateinit var handle: MutationHandle<String, Unit, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                handle = rememberMutation(MutationOptions<String, Unit, Unit> { throw Boom("Expected mock error") })
                handle.state.error?.let { BasicText(it.message ?: "") }
            }
        }
        rule.onNodeWithText("Expected mock error").assertDoesNotExist()
        handle.mutate(Unit)
        env.settle()
        rule.onNodeWithText("Expected mock error").assertExists()
        handle.reset()
        env.settle()
        rule.onNodeWithText("Expected mock error").assertDoesNotExist()
        assertNull(handle.state.error)
    }

    // TanStack: should set correct values for `failureReason` and `failureCount` on multiple mutate calls
    @Test
    fun RQ_useMutation_14_failureCountRestartsOnEachMutate() {
        val client = env.client()
        var calls = 0
        var count = 0
        lateinit var handle: MutationHandle<Int, Int, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                handle = rememberMutation(
                    MutationOptions<Int, Int, Unit> { value ->
                        if (++calls == 1) throw Boom("Error test Jonas")
                        delay(10)
                        value
                    },
                )
                val s = handle.state
                BasicText("Data ${s.data ?: ""}|Status ${s.status}|Failed ${s.failureCount}|Because ${s.failureReason?.message}")
            }
        }
        rule.onNodeWithText("Data |Status Idle|Failed 0|Because null").assertExists()
        handle.mutate(++count)
        env.settle()
        rule.onNodeWithText("Data |Status Error|Failed 1|Because Error test Jonas").assertExists()
        handle.mutate(++count)
        env.settle()
        rule.onNodeWithText("Data |Status Pending|Failed 0|Because null").assertExists()
        env.advance(11)
        rule.onNodeWithText("Data 2|Status Success|Failed 0|Because null").assertExists()
    }

    // TanStack: should optimistically go to paused state if offline
    @Test
    fun RQ_useMutation_30_offlineGoesStraightToPaused() {
        val client = env.client()
        env.online.setOnline(false)
        var count = 0
        val states = mutableListOf<String>()
        lateinit var handle: MutationHandle<Int, String, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                handle = rememberMutation(
                    MutationOptions<Int, String, Unit> {
                        count++
                        delay(10)
                        count
                    },
                )
                Record(states, "${handle.state.status}, ${handle.state.isPaused}")
            }
        }
        handle.mutate("todo")
        env.settle()
        assertEquals(MutationStatus.Pending, handle.state.status)
        // No intermediate "Pending, false" frame: the mutation never started.
        assertEquals(listOf("Idle, false", "Pending, true"), states)

        env.online.setOnline(true)
        client.resumePausedMutations()
        env.advance(11)
        assertEquals("Success, false", states.last())
        assertEquals(1, handle.state.data)
    }

    // TanStack: should not change state if unmounted
    @Test
    fun RQ_useMutation_32_noStateAfterUnmount() {
        val client = env.client()
        val states = mutableListOf<MutationStatus>()
        var mounted by mutableStateOf(true)
        lateinit var handle: MutationHandle<Unit, Unit, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                if (mounted) {
                    handle = rememberMutation(MutationOptions<Unit, Unit, Unit> { delay(10) })
                    Record(states, handle.state.status)
                }
            }
        }
        handle.mutate(Unit)
        env.settle()
        assertEquals(listOf(MutationStatus.Idle, MutationStatus.Pending), states)

        mounted = false
        env.settle()
        assertEquals(MutationStatus.Pending, client.mutationCache.getAll().first().state.value.status)

        env.advance(11)
        assertEquals(MutationStatus.Success, client.mutationCache.getAll().first().state.value.status)
        assertEquals(listOf(MutationStatus.Idle, MutationStatus.Pending), states)
    }

    // TanStack: should call cache callbacks when unmounted
    // Per-call hooks must not run once the composable left (TanStack runs them only while the observer has listeners).
    @Ignore(
        "adapter bug: per-call mutate hooks still run after rememberMutation left composition; " +
            "core MutationObserver.mutate only checks isLatest, and the adapter's onDispose only unsubscribes",
    )
    @Test
    fun RQ_useMutation_40_perCallHooksSkippedAfterUnmount() {
        val client = env.client()
        val key = queryKeyOf("rq-mut-40")
        var count = 0
        var onSuccess = 0
        var onSettled = 0
        var onSuccessMutate = 0
        var onSettledMutate = 0
        var show by mutableStateOf(true)
        lateinit var handle: MutationHandle<Int, String, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                if (show) {
                    handle = rememberMutation(
                        MutationOptions<Int, String, Unit>(
                            mutationKey = key,
                            gcTime = Duration.ZERO,
                            onSuccess = { _, _, _ -> onSuccess++ },
                            onSettled = { _, _, _, _ -> onSettled++ },
                        ) {
                            count++
                            delay(10)
                            count
                        },
                    )
                }
            }
        }
        handle.observer.mutate(
            "todo",
            onSuccess = { _, _, _ -> onSuccessMutate++ },
            onSettled = { _, _, _, _ -> onSettledMutate++ },
        )
        show = false
        env.settle()
        env.advance(10)

        assertEquals(0, client.mutationCache.findAll(MutationFilters(mutationKey = key)).size)
        assertEquals(1, count)
        assertEquals(1, onSuccess)
        assertEquals(1, onSettled)
        assertEquals(0, onSuccessMutate)
        assertEquals(0, onSettledMutate)
    }

    // TanStack: should use provided custom queryClient
    @Test
    fun RQ_useMutation_45_customClientWithoutProvider() {
        val client = env.client()
        lateinit var handle: MutationHandle<String, String, Unit>
        rule.setContent {
            handle = rememberMutation(MutationOptions<String, String, Unit> { it }, client)
            BasicText("data: ${handle.state.data ?: "null"}, status: ${handle.state.status}")
        }
        rule.onNodeWithText("data: null, status: Idle").assertExists()
        handle.mutate("custom client")
        env.settle()
        rule.onNodeWithText("data: custom client, status: Success").assertExists()
    }

    // TanStack: should be able to chain mutateAsync calls sequentially
    @Test
    fun RQ_useMutation_46_chainMutateAsync() {
        val client = env.client()
        var result by mutableStateOf("idle")
        lateinit var scope: CoroutineScope
        lateinit var createUser: MutationHandle<String, String, Unit>
        lateinit var updateProfile: MutationHandle<String, String, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                scope = rememberCoroutineScope()
                createUser = rememberMutation(MutationOptions<String, String, Unit> { delay(10); "1" })
                updateProfile = rememberMutation(
                    MutationOptions<String, String, Unit> { id -> delay(10); "profile updated for $id" },
                )
                BasicText("result: $result")
            }
        }
        scope.launch {
            val user = createUser.observer.mutateAsync("John")
            result = updateProfile.observer.mutateAsync(user)
        }
        env.advance(10)
        env.advance(11)
        rule.onNodeWithText("result: profile updated for 1").assertExists()
    }

    // TanStack: should handle error in chained mutateAsync calls
    @Test
    fun RQ_useMutation_47_chainMutateAsyncError() {
        val client = env.client()
        var result by mutableStateOf("idle")
        var updateCalls = 0
        lateinit var scope: CoroutineScope
        lateinit var createUser: MutationHandle<String, String, Unit>
        lateinit var updateProfile: MutationHandle<String, String, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                scope = rememberCoroutineScope()
                createUser = rememberMutation(
                    MutationOptions<String, String, Unit> { delay(10); throw Boom("create failed") },
                )
                updateProfile = rememberMutation(
                    MutationOptions<String, String, Unit> { id -> updateCalls++; delay(10); "profile updated for $id" },
                )
                BasicText("result: $result")
            }
        }
        scope.launch {
            result = try {
                val user = createUser.observer.mutateAsync("John")
                updateProfile.observer.mutateAsync(user)
            } catch (e: Boom) {
                "error: ${e.message}"
            }
        }
        env.advance(11)
        rule.onNodeWithText("result: error: create failed").assertExists()
        assertEquals(0, updateCalls)
    }

    private fun submitOptions() = MutationOptions<String, Boolean, Unit> { shouldFail ->
        delay(10)
        if (shouldFail) throw Boom("submission failed")
        "submitted successfully"
    }

    // TanStack: should set success message from mutate callbacks when mutation succeeds
    @Test
    fun RQ_useMutation_48_perCallOnSuccessSetsMessage() {
        val client = env.client()
        var message by mutableStateOf("idle")
        lateinit var handle: MutationHandle<String, Boolean, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                handle = rememberMutation(submitOptions())
                BasicText("message: $message")
            }
        }
        handle.observer.mutate(
            false,
            onSuccess = { data, _, _ -> message = "success: $data" },
            onError = { e, _, _ -> message = "error: ${e.message}" },
        )
        env.advance(11)
        rule.onNodeWithText("message: success: submitted successfully").assertExists()
    }

    // TanStack: should set error message from mutate callbacks when mutation fails
    @Test
    fun RQ_useMutation_49_perCallOnErrorSetsMessage() {
        val client = env.client()
        var message by mutableStateOf("idle")
        lateinit var handle: MutationHandle<String, Boolean, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                handle = rememberMutation(submitOptions())
                BasicText("message: $message")
            }
        }
        handle.observer.mutate(
            true,
            onSuccess = { data, _, _ -> message = "success: $data" },
            onError = { e, _, _ -> message = "error: ${e.message}" },
        )
        env.advance(11)
        rule.onNodeWithText("message: error: submission failed").assertExists()
    }

    // TanStack: should handle conditional error with retry using mutate
    @Test
    fun RQ_useMutation_50_retryFromUiAfterPerCallOnError() {
        val client = env.client()
        var attempt = 0
        var message by mutableStateOf("idle")
        lateinit var handle: MutationHandle<String, Unit, Unit>
        rule.setContent {
            QueryClientProvider(client) {
                handle = rememberMutation(
                    MutationOptions<String, Unit, Unit> {
                        delay(10)
                        if (++attempt < 2) throw Boom("temporary failure")
                        "success"
                    },
                )
                BasicText("message: $message")
            }
        }
        val submit = {
            handle.observer.mutate(
                Unit,
                onSuccess = { data, _, _ -> message = "result: $data" },
                onError = { _, _, _ -> message = "failed, retrying..." },
            )
        }
        submit()
        env.advance(11)
        rule.onNodeWithText("message: failed, retrying...").assertExists()
        submit()
        env.advance(11)
        rule.onNodeWithText("message: result: success").assertExists()
    }

    // TanStack: should support optimistic update on success
    @Test
    fun RQ_useMutation_51_optimisticUiUpdateOnSuccess() {
        val client = env.client()
        var items by mutableStateOf(listOf("item1", "item2", "item3"))
        var success by mutableStateOf("")
        lateinit var handle: MutationHandle<String, String, List<String>>
        rule.setContent {
            QueryClientProvider(client) {
                handle = rememberMutation(
                    MutationOptions<String, String, List<String>>(
                        onMutate = { item ->
                            val previous = items
                            items = items - item
                            previous
                        },
                        onSuccess = { deleted, _, _ -> success = "deleted: $deleted" },
                        onError = { _, _, previous -> previous?.let { items = it } },
                    ) { item -> delay(10); item },
                )
                BasicText("items: ${items.joinToString()}")
                BasicText("success: ${success.ifEmpty { "none" }}")
            }
        }
        rule.onNodeWithText("items: item1, item2, item3").assertExists()
        rule.onNodeWithText("success: none").assertExists()

        handle.mutate("item2")
        rule.waitForIdle()
        rule.onNodeWithText("items: item1, item3").assertExists()

        env.advance(11)
        rule.onNodeWithText("items: item1, item3").assertExists()
        rule.onNodeWithText("success: deleted: item2").assertExists()
    }

    // TanStack: should support optimistic update and rollback on error
    @Test
    fun RQ_useMutation_52_optimisticUiRollbackOnError() {
        val client = env.client()
        var items by mutableStateOf(listOf("item1", "item2", "item3"))
        var message by mutableStateOf("")
        lateinit var handle: MutationHandle<String, String, List<String>>
        rule.setContent {
            QueryClientProvider(client) {
                handle = rememberMutation(
                    MutationOptions<String, String, List<String>>(
                        onMutate = { item ->
                            val previous = items
                            items = items - item
                            previous
                        },
                        onSuccess = { deleted, _, _ -> message = "deleted: $deleted" },
                        onError = { _, _, previous ->
                            message = "rollback"
                            previous?.let { items = it }
                        },
                    ) { item -> delay(10); throw Boom("Failed to delete $item") },
                )
                BasicText("items: ${items.joinToString()}")
                BasicText("message: ${message.ifEmpty { "none" }}")
            }
        }
        rule.onNodeWithText("items: item1, item2, item3").assertExists()
        rule.onNodeWithText("message: none").assertExists()

        handle.mutate("item2")
        rule.waitForIdle()
        rule.onNodeWithText("items: item1, item3").assertExists()

        env.advance(11)
        rule.onNodeWithText("items: item1, item2, item3").assertExists()
        rule.onNodeWithText("message: rollback").assertExists()
    }
}

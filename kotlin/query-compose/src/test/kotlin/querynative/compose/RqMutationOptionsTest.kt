package querynative.compose

import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.getValue
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import kotlinx.coroutines.delay
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import querynative.MutationFilters
import querynative.MutationOptions
import querynative.MutationStatus
import querynative.queryKeyOf

/** TanStack `mutationOptions(...)` is an identity helper; here a shared [MutationOptions] value plays its role. */
@RunWith(RobolectricTestRunner::class)
class RqMutationOptionsTest {
    @get:Rule
    val rule = createComposeRule()

    private val env = TestEnv(rule)

    private val keyed = MutationOptions<String, Unit, Unit>(mutationKey = queryKeyOf("rq-mo-1")) { delay(50); "data1" }
    private val unkeyed = MutationOptions<String, Unit, Unit> { delay(50); "data2" }
    private val keyedFast = MutationOptions<String, Unit, Unit>(mutationKey = queryKeyOf("rq-mo-2")) { delay(10); "data1" }
    private val unkeyedFast = MutationOptions<String, Unit, Unit> { delay(10); "data2" }

    /** Renders "mutating: n" for [filters] next to one mutation per option value; returns the handles. */
    private fun isMutatingPage(
        filters: MutationFilters,
        vararg options: MutationOptions<String, Unit, Unit>,
    ): List<MutationHandle<String, Unit, Unit>> {
        val client = env.client()
        val handles = arrayOfNulls<MutationHandle<String, Unit, Unit>>(options.size)
        rule.setContent {
            QueryClientProvider(client) {
                val isMutating by rememberIsMutating(filters)
                BasicText("mutating: $isMutating")
                options.forEachIndexed { i, o -> handles[i] = rememberMutation(o) }
            }
        }
        return handles.map { requireNotNull(it) }
    }

    private fun mutationStatePage(
        filters: MutationFilters,
        vararg options: MutationOptions<String, Unit, Unit>,
    ): List<MutationHandle<String, Unit, Unit>> {
        val client = env.client()
        val handles = arrayOfNulls<MutationHandle<String, Unit, Unit>>(options.size)
        rule.setContent {
            QueryClientProvider(client) {
                options.forEachIndexed { i, o -> handles[i] = rememberMutation(o) }
                val data by rememberMutationState(filters) { it.state.value.data }
                BasicText("results: $data")
            }
        }
        return handles.map { requireNotNull(it) }
    }

    private fun checkIsMutating(filters: MutationFilters, peak: Int, vararg options: MutationOptions<String, Unit, Unit>) {
        val handles = isMutatingPage(filters, *options)
        rule.onNodeWithText("mutating: 0").assertExists()
        handles.forEach { it.mutate(Unit) }
        env.settle()
        rule.onNodeWithText("mutating: $peak").assertExists()
        env.advance(51)
        rule.onNodeWithText("mutating: 0").assertExists()
    }

    // TanStack: should return the number of fetching mutations when used with useIsMutating (with mutationKey in mutationOptions)
    @Test
    fun RQ_mutationOptions_3_isMutatingWithKeyedOptions() = checkIsMutating(MutationFilters(), 1, keyed)

    // TanStack: should return the number of fetching mutations when used with useIsMutating (without mutationKey in mutationOptions)
    @Test
    fun RQ_mutationOptions_4_isMutatingWithUnkeyedOptions() = checkIsMutating(MutationFilters(), 1, unkeyed)

    // TanStack: should return the number of fetching mutations when used with useIsMutating
    @Test
    fun RQ_mutationOptions_5_isMutatingWithTwoOptions() = checkIsMutating(MutationFilters(), 2, keyed, unkeyed)

    // TanStack: should return the number of fetching mutations when used with useIsMutating (filter mutationOpts1.mutationKey)
    @Test
    fun RQ_mutationOptions_6_isMutatingFilteredByFirstKey() =
        checkIsMutating(MutationFilters(mutationKey = keyed.mutationKey), 1, keyed, unkeyed)

    private fun checkMutationState(filters: MutationFilters, expected: String, vararg options: MutationOptions<String, Unit, Unit>) {
        val handles = mutationStatePage(filters, *options)
        rule.onNodeWithText("results: []").assertExists()
        handles.forEach { it.mutate(Unit) }
        env.advance(11)
        rule.onNodeWithText("results: $expected").assertExists()
    }

    // TanStack: should return the number of fetching mutations when used with useMutationState (with mutationKey in mutationOptions)
    @Test
    fun RQ_mutationOptions_11_mutationStateWithKeyedOptions() = checkMutationState(
        MutationFilters(mutationKey = keyedFast.mutationKey, status = MutationStatus.Success),
        "[data1]",
        keyedFast,
    )

    // TanStack: should return the number of fetching mutations when used with useMutationState (without mutationKey in mutationOptions)
    @Test
    fun RQ_mutationOptions_12_mutationStateWithUnkeyedOptions() =
        checkMutationState(MutationFilters(status = MutationStatus.Success), "[data2]", unkeyedFast)

    // TanStack: should return the number of fetching mutations when used with useMutationState
    @Test
    fun RQ_mutationOptions_13_mutationStateWithTwoOptions() =
        checkMutationState(MutationFilters(status = MutationStatus.Success), "[data1, data2]", keyedFast, unkeyedFast)

    // TanStack: should return the number of fetching mutations when used with useMutationState (filter mutationOpts1.mutationKey)
    @Test
    fun RQ_mutationOptions_14_mutationStateFilteredByFirstKey() = checkMutationState(
        MutationFilters(mutationKey = keyedFast.mutationKey, status = MutationStatus.Success),
        "[data1]",
        keyedFast,
        unkeyedFast,
    )
}

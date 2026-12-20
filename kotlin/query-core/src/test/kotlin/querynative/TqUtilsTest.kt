package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Ports of TanStack `utils.test.tsx` (commit 40991b1). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqUtilsTest {

    private val nested = mapOf("a" to mapOf("b" to "b"), "c" to "c", "d" to listOf(mapOf("d" to "d ")))
    private val nestedEmptyD = mapOf("a" to mapOf("b" to "b"), "c" to "c", "d" to emptyList<Any>())

    @Test
    fun TQ_utils_21_partialMatchWhenKeyIncludesFilter() {
        assertTrue(queryKeyOf(nested).matches(queryKeyOf(nestedEmptyD)))
    }

    @Test
    fun TQ_utils_22_noPartialMatchWhenKeyDoesNotIncludeFilter() {
        assertFalse(queryKeyOf(nestedEmptyD).matches(queryKeyOf(nested)))
    }

    @Test
    fun TQ_utils_24_shorterKeyDoesNotMatchLongerFilter() {
        assertFalse(queryKeyOf(1).matches(queryKeyOf(1, null)))
    }

    @Test
    fun TQ_utils_25_nullPartDoesNotMatchNonNullFilter() {
        assertFalse(queryKeyOf(null).matches(queryKeyOf(nested)))
    }

    @Test
    fun TQ_utils_26_nestedNullDoesNotMatchNonNullFilter() {
        val key = mapOf("a" to null, "c" to "c", "d" to emptyList<Any>())
        assertFalse(queryKeyOf(key).matches(queryKeyOf(nested)))
    }

    @Test
    fun TQ_utils_27_nonNullPartDoesNotMatchNullFilter() {
        assertFalse(queryKeyOf(nestedEmptyD).matches(queryKeyOf(null)))
    }

    @Test
    fun TQ_utils_28_nonNullNestedDoesNotMatchNullFilterValue() {
        val filter = mapOf("a" to null, "c" to "c", "d" to listOf(mapOf("d" to "d ")))
        assertFalse(queryKeyOf(nestedEmptyD).matches(queryKeyOf(filter)))
    }

    @Test
    fun TQ_utils_30_listPartDoesNotMatchEmptyMapFilter() {
        assertFalse(queryKeyOf("todos", listOf("a")).matches(queryKeyOf("todos", emptyMap<String, Any>())))
    }

    @Test
    fun TQ_utils_56_mutationWithoutKeyNeverMatchesAKeyFilter() = runTest {
        val client = testClient()
        val mutation = client.buildMutation(MutationOptions<Unit, Unit, Unit> { }, Unit)
        assertFalse(MutationFilters(mutationKey = queryKeyOf("m")).matches(mutation))
        assertTrue(MutationFilters().matches(mutation))
    }

    @Test
    fun TQ_utils_60_appendKeepsTheLastMaxWhenAlreadyOverMax() {
        assertEquals(listOf(4, 5, 6), listOf(1, 2, 3, 4, 5).addBounded(6, 3))
    }

    @Test
    fun TQ_utils_61_appendWithMaxZeroKeepsEverything() {
        assertEquals(listOf(1, 2, 3, 4), listOf(1, 2, 3).addBounded(4, 0))
    }

    @Test
    fun TQ_utils_65_prependKeepsTheFirstMaxWhenAlreadyOverMax() {
        assertEquals(listOf(6, 1, 2), listOf(1, 2, 3, 4, 5).addBounded(6, 3, prepend = true))
    }

    @Test
    fun TQ_utils_66_prependWithMaxZeroKeepsEverything() {
        assertEquals(listOf(4, 1, 2, 3), listOf(1, 2, 3).addBounded(4, 0, prepend = true))
    }

    @Test
    fun TQ_utils_71_nestedMapKeyOrderDoesNotMatter() {
        val one = queryKeyOf(mapOf("a" to mapOf("d" to 4, "c" to 3), "b" to 2))
        val two = queryKeyOf(mapOf("b" to 2, "a" to mapOf("c" to 3, "d" to 4)))
        assertEquals(one, two)
        assertEquals(one.hashCode(), two.hashCode())
    }
}

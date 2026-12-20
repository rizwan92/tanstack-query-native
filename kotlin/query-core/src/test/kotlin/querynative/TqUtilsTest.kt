package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotSame
import kotlin.test.assertSame
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds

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

    // ---- Wave 2 ----

    @Test
    fun TQ_utils_1_customKeyHashFunctionIsUsed() = runTest {
        val client = testClient()
        val key = queryKeyOf("test", mapOf("a" to 1, "b" to 2))
        val seen = mutableListOf<QueryKey>()
        client.prefetchQuery(QueryOptions(key, queryKeyHashFn = { seen += it; "custom-hash" }) { "data" })
        assertEquals(key, seen.first())
        assertEquals("custom-hash", client.findQueries().single().queryHash)
    }

    @Test
    fun TQ_utils_35_equalListKeepsThePreviousInstance() {
        val prev = mutableListOf(1, 2)
        assertSame(prev, replaceEqualDeep(prev, mutableListOf(1, 2)))
    }

    @Test
    fun TQ_utils_36_longerListIsACopy() {
        val prev = mutableListOf(1, 2)
        val next = mutableListOf(1, 2, 3)
        val result = replaceEqualDeep(prev, next)
        assertEquals(next, result)
        assertNotSame(prev, result)
        assertNotSame(next, result)
    }

    @Test
    fun TQ_utils_37_shorterListIsACopy() {
        val prev = mutableListOf(1, 2, 3)
        val next = mutableListOf(1, 2)
        val result = replaceEqualDeep(prev, next)
        assertEquals(next, result)
        assertNotSame(prev, result)
        assertNotSame(next, result)
    }

    @Test
    fun TQ_utils_38_equalEmptyListKeepsThePreviousInstance() {
        val prev = mutableListOf<Any>()
        assertSame(prev, replaceEqualDeep(prev, mutableListOf<Any>()))
    }

    @Test
    fun TQ_utils_39_equalEmptyMapKeepsThePreviousInstance() {
        val prev = mutableMapOf<String, Any>()
        assertSame(prev, replaceEqualDeep(prev, mutableMapOf<String, Any>()))
    }

    @Test
    fun TQ_utils_40_equalMapKeepsThePreviousInstance() {
        val prev = mutableMapOf("a" to "a")
        assertSame(prev, replaceEqualDeep(prev, mutableMapOf("a" to "a")))
    }

    @Test
    fun TQ_utils_41_changedMapValuesAreReplacedOthersReused() {
        val prev = mapOf("a" to mutableMapOf("b" to "b"), "c" to "c")
        val next = mapOf("a" to mutableMapOf("b" to "b"), "c" to "d")
        val result = replaceEqualDeep(prev, next)
        assertEquals(next, result)
        assertNotSame(prev, result)
        assertNotSame(next, result)
        assertSame(prev["a"], result["a"])
        assertSame(next["c"], result["c"])
    }

    @Test
    fun TQ_utils_42_changedListItemsAreReplacedOthersReused() {
        val prev = listOf(1, mapOf("a" to "a"), mapOf("b" to mapOf("b" to "b")), listOf(1))
        val next = listOf(1, mapOf("a" to "a"), mapOf("b" to mapOf("b" to "c")), listOf(1))
        val result = replaceEqualDeep(prev, next)
        assertEquals(next, result)
        assertNotSame(prev, result)
        assertNotSame(next, result)
        assertSame(prev[1], result[1])
        assertNotSame(next[2], result[2])
        assertEquals(next[2], result[2])
        assertSame(prev[3], result[3])
    }

    @Test
    fun TQ_utils_43_shorterListReusesUnchangedItems() {
        val prev = listOf(mapOf("a" to "a"), mapOf("b" to "b"), mapOf("c" to "c"))
        val next = listOf(mapOf("a" to "a"), mapOf("b" to "b"))
        val result = replaceEqualDeep(prev, next)
        assertEquals(next, result)
        assertNotSame(prev, result)
        assertNotSame(next, result)
        assertSame(prev[0], result[0])
        assertSame(prev[1], result[1])
        assertEquals(2, result.size)
    }

    @Test
    fun TQ_utils_44_longerListReusesUnchangedItems() {
        val prev = listOf(mapOf("a" to "a"), mapOf("b" to "b"))
        val next = listOf(mapOf("a" to "a"), mapOf("b" to "b"), mapOf("c" to "c"))
        val result = replaceEqualDeep(prev, next)
        assertEquals(next, result)
        assertNotSame(prev, result)
        assertNotSame(next, result)
        assertSame(prev[0], result[0])
        assertSame(prev[1], result[1])
        assertSame(next[2], result[2])
    }

    private fun todo(id: String, done: Boolean) = mapOf("id" to id, "meta" to mapOf("createdAt" to 0), "state" to mapOf("done" to done))

    @Test
    fun TQ_utils_49_nestedChangeReplacesEveryParentMap() {
        val prev = mapOf("todo" to todo("1", false), "otherTodo" to todo("2", true))
        val next = mapOf("todo" to todo("1", true), "otherTodo" to todo("2", true))
        val result = replaceEqualDeep(prev, next)
        assertEquals(next, result)
        assertNotSame(prev, result)
        assertNotSame(next, result)
        val todo = result["todo"]!!
        assertNotSame(prev["todo"], todo)
        assertNotSame(next["todo"], todo)
        assertSame(prev["todo"]!!["meta"], todo["meta"])
        assertNotSame(next["todo"]!!["state"], todo["state"])
        assertEquals(mapOf("done" to true), todo["state"])
        assertSame(prev["otherTodo"], result["otherTodo"])
    }

    @Test
    fun TQ_utils_50_nestedChangeReplacesEveryParentList() {
        val prev = mapOf("todos" to listOf(todo("1", false), todo("2", true)))
        val next = mapOf("todos" to listOf(todo("1", true), todo("2", true)))
        val result = replaceEqualDeep(prev, next)
        assertEquals(next, result)
        assertNotSame(prev, result)
        val todos = result["todos"]!!
        assertNotSame(prev["todos"], todos)
        assertNotSame(next["todos"], todos)
        assertNotSame(prev["todos"]!![0], todos[0])
        assertNotSame(next["todos"]!![0], todos[0])
        assertSame(prev["todos"]!![0]["meta"], todos[0]["meta"])
        assertNotSame(next["todos"]!![0]["state"], todos[0]["state"])
        assertSame(prev["todos"]!![1], todos[1])
    }

    @Test
    fun TQ_utils_74_negativeDurationsAreRejected() {
        val key = queryKeyOf("utils")
        assertFailsWith<IllegalArgumentException> { StaleTime((-1).milliseconds) }
        assertFailsWith<IllegalArgumentException> { QueryOptions<String>(key, gcTime = (-1).milliseconds) }
        assertFailsWith<IllegalArgumentException> { QueryOptions<String>(key, refetchInterval = (-1).milliseconds) }
    }

    @Test
    fun TQ_utils_81_skipTokenFailsWithMissingQueryFunction() = runTest {
        val client = testClient()
        val key = queryKeyOf("skip")
        val error = assertFailsWith<MissingQueryFunctionException> { client.fetchQuery(QueryOptions<String>(key, queryFn = skipToken)) }
        assertEquals(key, error.queryKey)
    }
}

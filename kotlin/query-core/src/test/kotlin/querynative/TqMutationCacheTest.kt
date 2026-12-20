package querynative

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals

/** Ports of TanStack `mutationCache.test.tsx` (commit 40991b1). */
@OptIn(ExperimentalCoroutinesApi::class)
class TqMutationCacheTest {

    @Test
    fun TQ_mutationCache_7_optionOnMutateRunsSynchronously() = runTest {
        val client = testClient()
        val states = mutableListOf<String>()
        client.mutation(
            MutationOptions<Int, String, String>(mutationKey = queryKeyOf("m"), onMutate = { states += "onMutate"; "context" }) { delay(10); 5 },
        ).mutate("vars")
        assertEquals(listOf("onMutate"), states)
    }
}

package querynative.compose

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.createComposeRule
import kotlinx.coroutines.delay
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import querynative.DefaultOptions
import querynative.QueryCache
import querynative.QueryDefaults
import querynative.QueryFilters
import querynative.QueryKey
import querynative.QueryOptions
import querynative.QueryResult
import querynative.queryKeyOf
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes

@RunWith(RobolectricTestRunner::class)
class RqQueryClientProviderTest {
    @get:Rule
    val rule = createComposeRule()

    private val env = TestEnv(rule)

    private fun QueryCache.dataOf(key: QueryKey): Any? =
        find(QueryFilters(queryKey = key))?.state?.value?.data

    // TanStack: should set a specific cache for all queries to use
    @Test
    fun RQ_QueryClientProvider_1_queriesUseProvidedClientsCache() {
        val cache = QueryCache()
        val client = env.client(queryCache = cache)
        val key = queryKeyOf("provider", 1)
        lateinit var latest: QueryResult<String>
        rule.setContent {
            QueryClientProvider(client) {
                val result by rememberQuery(QueryOptions(key) { delay(10); "test" })
                latest = result
            }
        }
        env.advance(11)
        assertEquals("test", latest.data)
        assertEquals("test", cache.dataOf(key))
    }

    // TanStack: should allow multiple caches to be partitioned
    @Test
    fun RQ_QueryClientProvider_2_siblingProvidersKeepSeparateCaches() {
        val cache1 = QueryCache()
        val cache2 = QueryCache()
        val client1 = env.client(queryCache = cache1)
        val client2 = env.client(queryCache = cache2)
        val key1 = queryKeyOf("provider", 2, "a")
        val key2 = queryKeyOf("provider", 2, "b")
        lateinit var latest1: QueryResult<String>
        lateinit var latest2: QueryResult<String>
        rule.setContent {
            QueryClientProvider(client1) {
                val result by rememberQuery(QueryOptions(key1) { delay(10); "test1" })
                latest1 = result
            }
            QueryClientProvider(client2) {
                val result by rememberQuery(QueryOptions(key2) { delay(10); "test2" })
                latest2 = result
            }
        }
        env.advance(11)
        assertEquals("test1", latest1.data)
        assertEquals("test2", latest2.data)
        assertEquals("test1", cache1.dataOf(key1))
        assertNull(cache1.find(QueryFilters(queryKey = key2)))
        assertNull(cache2.find(QueryFilters(queryKey = key1)))
        assertEquals("test2", cache2.dataOf(key2))
    }

    // TanStack: should use defaultOptions for queries when they don't provide their own config
    @Test
    fun RQ_QueryClientProvider_3_queriesUseClientDefaultOptions() {
        val cache = QueryCache()
        val client = env.client(
            defaults = DefaultOptions(queries = QueryDefaults(gcTime = Duration.INFINITE)),
            queryCache = cache,
        )
        val key = queryKeyOf("provider", 3)
        var show by mutableStateOf(true)
        lateinit var latest: QueryResult<String>
        rule.setContent {
            QueryClientProvider(client) {
                if (show) {
                    val result by rememberQuery(QueryOptions(key) { delay(10); "test" })
                    latest = result
                }
            }
        }
        env.advance(11)
        assertEquals("test", latest.data)

        // Query.options is not public: check the effect of gcTime = INFINITE instead (kept well past the 5 min default).
        show = false
        env.settle()
        env.advance(10.minutes.inWholeMilliseconds)
        assertNotNull(cache.find(QueryFilters(queryKey = key)))
        assertEquals("test", cache.dataOf(key))
    }

    // TanStack: useQueryClient › should throw an error if no query client has been set
    @Test
    fun RQ_QueryClientProvider_4_readingClientWithoutProviderThrows() {
        val seen = mutableListOf<Any>()
        val error = assertFailsWith<IllegalStateException> {
            rule.setContent {
                Record(seen, LocalQueryClient.current)
            }
        }
        assertTrue(seen.isEmpty())
        assertTrue(error.message!!.contains("QueryClientProvider"))
    }
}

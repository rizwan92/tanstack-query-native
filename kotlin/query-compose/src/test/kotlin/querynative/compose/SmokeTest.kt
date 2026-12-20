package querynative.compose

import androidx.compose.runtime.getValue
import androidx.compose.ui.test.junit4.createComposeRule
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import querynative.FetchStatus
import querynative.QueryOptions
import querynative.QueryResult
import querynative.QueryStatus
import querynative.queryKeyOf
import kotlin.test.assertEquals

@RunWith(RobolectricTestRunner::class)
class SmokeTest {
    @get:Rule
    val rule = createComposeRule()

    @Test
    fun smoke_rendersPendingThenSuccess() {
        val env = TestEnv(rule)
        val client = env.client()
        val api = FakeApi()
        val states = mutableListOf<QueryResult<String>>()
        rule.setContent {
            QueryClientProvider(client) {
                val result by rememberQuery(QueryOptions(queryKeyOf("k")) { api.get() })
                Record(states, result)
            }
        }
        env.advance(20)
        println(states.map { "${it.status}/${it.fetchStatus}/${it.data}" })
        assertEquals(QueryStatus.Pending to FetchStatus.Fetching, states.first().status to states.first().fetchStatus)
        assertEquals("v1", states.last().data)
        assertEquals(1, api.calls)
    }
}

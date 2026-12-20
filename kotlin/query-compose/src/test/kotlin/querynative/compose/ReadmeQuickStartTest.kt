package querynative.compose

import android.content.Context
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import kotlin.time.Duration.Companion.minutes
import querynative.MutationOptions
import querynative.QueryClient
import querynative.QueryOptions
import querynative.StaleTime
import querynative.queryKeyOf

// Compile-only: the README's Kotlin quick start, pasted between the markers by hand. If the API changes and this
// file stops compiling, update the README too. Material's Text/Button are stood in for (not a test dependency).

private data class Todo(val title: String)
private interface TodoApi {
    suspend fun todos(): List<Todo>
    suspend fun addTodo(title: String): Todo
}
@Composable private fun Text(text: String) = BasicText(text)
@Composable private fun Button(onClick: () -> Unit, enabled: Boolean = true, content: @Composable () -> Unit) = content()

@Suppress("unused")
private fun readmeSetup(context: Context, setContent: (@Composable () -> Unit) -> Unit, api: TodoApi) {
    // Once, e.g. in Application.onCreate (main thread):
    val queryClient = QueryClient(
        focusManager = AndroidFocusManager(),           // refetch stale data when the app comes back
        onlineManager = AndroidOnlineManager(context),  // pause while offline, refetch on reconnect
    )
    
    // In your Activity:
    setContent { QueryClientProvider(queryClient) { TodosScreen(api) } }
    
}

// --- README quick start (from val todosKey) ---
private val todosKey = queryKeyOf("todos")

@Composable
private fun TodosScreen(api: TodoApi) {
    val todos by rememberQuery(QueryOptions(todosKey, staleTime = StaleTime(1.minutes)) { api.todos() })
    val add = rememberMutation(
        MutationOptions<Todo, String, Unit>(
            mutationFn = { title -> api.addTodo(title) },
            onSuccess = { _, _, _ -> client.invalidateQueries(todosKey) }, // every screen showing todos refetches
        ),
    )
    when {
        todos.isPending -> Text("Loading…")
        todos.isError -> Text("Failed: ${todos.error?.message}")
        else -> Column {
            todos.data.orEmpty().forEach { Text(it.title) }
            Button(onClick = { add.mutate("Buy milk") }, enabled = !add.state.isPending) { Text("Add") }
        }
    }
}

// --- docs/android.md samples whose type inference is not obvious ---
private interface PagedApi { suspend fun page(page: Int): List<Todo> }

@Suppress("unused")
@Composable
private fun DocsPlaceholderSample(api: PagedApi, page: Int) {
    rememberQuery(QueryOptions(queryKeyOf("todos", page), placeholderData = { previous, _ -> previous }) { api.page(page) })
}

# Android (Kotlin and Compose)

Read [concepts.md](concepts.md) first. Install steps: [README](../README.md#install).
Modules: `query-core` (package `querynative`, pure Kotlin) and `query-compose` (package `querynative.compose`).

## Setup

Make one `QueryClient` for the whole app. Create the focus and network managers on the main thread.

```kotlin
class MyApp : Application() {
    lateinit var queryClient: QueryClient
        private set

    override fun onCreate() {
        super.onCreate()
        queryClient = QueryClient(
            defaultOptions = DefaultOptions(
                queries = QueryDefaults(staleTime = StaleTime(30.seconds), retry = RetryPolicy.times(2)),
            ),
            focusManager = AndroidFocusManager(),      // app foreground, from ProcessLifecycleOwner
            onlineManager = AndroidOnlineManager(this), // default network, needs ACCESS_NETWORK_STATE
        )
    }
}
```

Provide it to Compose:

```kotlin
setContent {
    QueryClientProvider((application as MyApp).queryClient) {
        AppNavigation()
    }
}
```

`AndroidFocusManager` makes "refetch on focus" work. `AndroidOnlineManager` makes paused fetches
continue when the network returns. Without them the client assumes the app is always focused and online.

## Queries

Put options in a small object so every screen uses the same key and function.

```kotlin
object TodoQueries {
    fun list(api: TodoApi) = QueryOptions(queryKeyOf("todos"), staleTime = StaleTime(1.minutes)) { api.todos() }
    fun detail(api: TodoApi, id: Int) = QueryOptions(queryKeyOf("todos", id)) { api.todo(id) }
}
```

The trailing lambda is the query function. Its parameter (`it`) is a `QueryFunctionContext` with `client`, `queryKey` and `meta`.

```kotlin
@Composable
fun TodoList(api: TodoApi) {
    val todos by rememberQuery(TodoQueries.list(api))   // State<QueryResult<List<Todo>>>
    when {
        todos.isLoading -> CircularProgressIndicator()
        todos.isError && todos.data == null -> ErrorView(todos.error) { todos.refetch() }
        else -> LazyColumn { items(todos.data.orEmpty()) { TodoRow(it) } }
    }
}
```

`rememberQuery` watches the query while the lifecycle is at least `STARTED`. Options may change on
every recomposition. A new key moves to the new query.

Keep the previous data on screen while a new key loads:

```kotlin
rememberQuery(QueryOptions(queryKeyOf("todos", page), placeholderData = { previous, _ -> previous }) { api.page(page) })
```

Transform data for this screen only (the cache keeps the raw data):

```kotlin
val titles by rememberQuery(TodoQueries.list(api)) { list -> list.map { it.title } }
```

## Dependent and disabled queries

Use `enabled` to wait for something.

```kotlin
val user by rememberQuery(UserQueries.current(api))
val userId = user.data?.id
val todos by rememberQuery(
    QueryOptions(queryKeyOf("todos", "user", userId), enabled = userId != null) { api.todosOf(userId!!) },
)
```

A disabled query does not fetch by itself. `refetch()` still works. You can also pass
`queryFn = skipToken` to show cached data only.

## Mutations

`rememberMutation` returns a `MutationHandle` with `mutate(variables)`, `reset()`, `observer` and `state`.

```kotlin
@Composable
fun AddTodoButton(api: TodoApi) {
    val add = rememberMutation(
        MutationOptions<Todo, String, Unit> { title -> api.add(title) },
    )
    Button(onClick = { add.mutate("Buy milk") }, enabled = !add.state.isPending) {
        Text(if (add.state.isPending) "Saving" else "Add")
    }
}
```

`add.state` has `status`, `data`, `error`, `variables`, `isPending`, `isSuccess`, `isError`, `isPaused`.
Call `add.observer.mutateAsync(title)` from a coroutine if you need the result or the exception.

### Optimistic update with rollback

```kotlin
val toggle = rememberMutation(
    MutationOptions<Todo, Todo, List<Todo>?>(
        onMutate = { todo ->
            client.cancelQueries(queryKeyOf("todos"))                       // stop a refetch that would overwrite us
            val before = client.getQueryData<List<Todo>>(queryKeyOf("todos"))
            client.setQueryData<List<Todo>>(queryKeyOf("todos")) { list ->
                list?.map { if (it.id == todo.id) todo.copy(done = !todo.done) else it }
            }
            before                                                           // this is the `context`
        },
        onError = { _, _, before ->
            if (before != null) client.setQueryData<List<Todo>>(queryKeyOf("todos")) { before }
        },
        onSettled = { _, _, _, _ -> client.invalidateQueries(queryKeyOf("todos")) },
    ) { todo -> api.toggle(todo.id) },
)
```

Inside the hooks and the function, `this` is a `MutationFunctionContext` with `client`, `meta` and
`mutationKey`. Hooks may suspend. A hook that awaits `invalidateQueries` delays `success` until the refetch is done.

Useful options: `mutationKey`, `retry`, `networkMode`, `scope` (mutations with the same `scope` id run one
at a time, in call order), `meta`. Offline, a mutation waits (`isPaused`) and runs when the network returns.

## Infinite queries

```kotlin
@Composable
fun Feed(api: TodoApi) {
    val feed by rememberInfiniteQuery(
        InfiniteQueryOptions<TodoPage, Int>(
            queryKey = queryKeyOf("todos", "paged"),
            initialPageParam = 1,
            getNextPageParam = { last, _, lastParam, _ -> if (last.hasMore) lastParam + 1 else null },
        ) { ctx -> api.page(ctx.pageParam) },
    )
    LazyColumn {
        items(feed.pages.flatMap { it.items }) { TodoRow(it) }
        item {
            if (feed.hasNextPage) Button(onClick = { feed.fetchNextPage() }, enabled = !feed.isFetchingNextPage) { Text("More") }
        }
    }
}
```

Also available: `getPreviousPageParam`, `fetchPreviousPage()`, `maxPages`, `hasPreviousPage`, `isFetchingNextPage`.
A refetch reloads every loaded page in order. Infinite queries have no `select` yet.

## Invalidation and cache writes

```kotlin
val client = LocalQueryClient.current
val scope = rememberCoroutineScope()
scope.launch { client.invalidateQueries(queryKeyOf("todos")) }
```

`invalidateQueries` suspends. See [cache-api.md](cache-api.md) for every method.

## Prefetch

Start a fetch before the screen that needs it appears:

```kotlin
PrefetchQuery(TodoQueries.detail(api, id))     // in composition; does nothing if the key is already cached
client.prefetchQuery(TodoQueries.detail(api, id)) // suspend, from a click handler
```

When the next screen calls `rememberQuery` with the same options, it reads the cache. Pass the id, not the data.

## Use outside Compose

Use a `QueryObserver` in a ViewModel. It does not depend on Compose.

```kotlin
class TodosViewModel(private val client: QueryClient, api: TodoApi) : ViewModel() {
    private val observer = QueryObserver(client, TodoQueries.list(api))
    val todos: StateFlow<QueryResult<List<Todo>>> = observer.result
    private val addMutation = client.mutation(MutationOptions<Todo, String, Unit> { title -> api.add(title) })
    val adding: StateFlow<MutationState<Todo, String, Unit>> = addMutation.state

    init { observer.subscribe(); addMutation.subscribe() }
    fun add(title: String) = addMutation.mutate(title)
    fun refresh() = observer.refetch()
    override fun onCleared() { observer.unsubscribe(); addMutation.unsubscribe() }
}
```

The query is active between `subscribe()` and `unsubscribe()`. For a `Flow`, use
`client.watch(options)`; it subscribes on collect and unsubscribes when the collector ends. Use
`observer.setOptions(newOptions)` to change the key.

Query functions and mutation hooks run in the client's `scope` (default `Dispatchers.Default`), not on the main thread.

## Error handling

The library treats any thrown exception as a failed fetch. Turn your API failures into exceptions
inside the function.

```kotlin
class ApiException(val code: Int, message: String) : Exception(message)

fun <T> Response<T>.bodyOrThrow(): T {
    if (!isSuccessful) throw ApiException(code(), message())
    return body() ?: throw ApiException(code(), "Empty body")
}

QueryOptions(
    queryKey = queryKeyOf("todos"),
    retry = RetryPolicy { failures, error -> failures < 3 && !(error is ApiException && error.code in 400..499) },
) { api.todos().bodyOrThrow() }
```

- Retrofit suspend functions already throw `HttpException`. Ktor throws `ResponseException`.
- Do not retry 4xx errors. Retry network errors and 5xx.
- Rethrow `CancellationException`. Never catch it in the function.
- `result.error` is a `Throwable`. Map it to a message in the UI.
- An error after data keeps the data (`isError` is true and `data` is not null).
- Log every query error in one place: `QueryClient(queryCache = QueryCache(onError = { error, query -> log(error) }))`.

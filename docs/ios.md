# iOS (Swift and SwiftUI)

Read [concepts.md](concepts.md) first. Install steps: [README](../README.md#install).
Modules: `QueryNative` (core, no UI) and `QueryNativeSwiftUI` (property wrappers). Needs iOS 17 or newer.

`QueryClient`, observers and caches run on the main actor. Query functions and mutation functions
are `@Sendable async throws` and run off the main actor. Data types must be `Sendable`.

## Setup

Make one `QueryClient` and put it on the root view. `.queryClient(_:)` also feeds the client with
`scenePhase` (focus) and `NWPathMonitor` (network).

```swift
import SwiftUI
import QueryNative
import QueryNativeSwiftUI

@main
struct MyApp: App {
    @State private var client = QueryClient(
        defaultOptions: DefaultOptions(queries: QueryDefaults(staleTime: .seconds(30), retry: 2))
    )

    var body: some Scene {
        WindowGroup {
            RootView().queryClient(client)
        }
    }
}
```

Pass `wirePlatform: false` to `.queryClient(_:wirePlatform:)` if you drive the managers yourself.

## Queries

Put options in one place so every screen uses the same key and function.

```swift
struct Todo: Sendable, Equatable, Identifiable { var id: Int; var title: String; var done: Bool }

enum TodoQueries {
    static let list = QueryOptions<[Todo]>(
        queryKey: ["todos"],
        queryFn: { _ in try await TodoAPI.shared.todos() },
        staleTime: .minutes(1)
    )

    static func detail(_ id: Int) -> QueryOptions<Todo> {
        QueryOptions<Todo>(queryKey: QueryKey("todos", id), queryFn: { _ in try await TodoAPI.shared.todo(id) })
    }
}
```

`staleTime` takes a value such as `.seconds(30)`, `.minutes(1)`, `.infinite` or `.static`.
`queryFn` gets a `QueryFunctionContext` with `queryKey`, `client` and `meta`.

```swift
struct TodoList: View {
    @Query(TodoQueries.list) var todos

    var body: some View {
        if todos.isLoading {
            ProgressView()
        } else if todos.isError && todos.data == nil {
            ErrorView(error: todos.error) { Task { await todos.refetch() } }
        } else {
            List(todos.data ?? []) { Text($0.title) }
        }
    }
}
```

`@Query` subscribes while the view exists and redraws on every new `QueryResult`.
`$todos` is the `QueryObserver` (nil before the first update).

A query that depends on a view's own value needs an `init`:

```swift
struct TodoDetail: View {
    @Query<Todo, Todo> var todo: QueryResult<Todo>
    init(id: Int) { _todo = Query(TodoQueries.detail(id)) }
    var body: some View { Text(todo.data?.title ?? "") }
}
```

Keep the previous data while a new key loads: `placeholderData: .keepPreviousData`.
Transform data for one view: `@Query(TodoQueries.list, select: { $0.map(\.title) }) var titles`.

## Dependent and disabled queries

```swift
QueryOptions<[Todo]>(
    queryKey: QueryKey("todos", "user", userId),     // userId is Int?
    queryFn: { _ in try await TodoAPI.shared.todos(of: userId!) },
    enabled: .value(userId != nil)
)
```

A disabled query does not fetch by itself. `refetch()` still works. Use `queryFn: .skip` for cached data only.

## Mutations

```swift
enum TodoMutations {
    static let add = MutationOptions<Todo, String, Void>(
        mutationFn: { title, _ in try await TodoAPI.shared.add(title) },
        onSuccess: { _, _, _, ctx in await ctx.client.invalidateQueries(["todos"]) }
    )
}

struct AddButton: View {
    @Mutation(TodoMutations.add) var addTodo

    var body: some View {
        Button(addTodo.isPending ? "Saving" : "Add") { addTodo.mutate("Buy milk") }
            .disabled(addTodo.isPending)
    }
}
```

The observer has `mutate(_:)` (fire and forget), `mutateAsync(_:)` (returns or throws), `reset()`,
`state`, `status`, `data`, `error`, `isPending`, `isSuccess`, `isError`, `isPaused`.
The function and every hook get a last argument `ctx`, a `MutationFunctionContext` with `client`, `meta` and `mutationKey`. Hooks after `onMutate` also get its result.
A hook that awaits `invalidateQueries` delays `success` until the refetch is done.

### Optimistic update with rollback

```swift
struct Snapshot: Sendable { var todos: [Todo]? }

static let toggle = MutationOptions<Todo, Todo, Snapshot>(
    mutationFn: { todo, _ in try await TodoAPI.shared.toggle(todo.id) },
    onMutate: { todo, ctx in
        await ctx.client.cancelQueries(["todos"])                 // stop a refetch that would overwrite us
        let before = ctx.client.getQueryData(["todos"], as: [Todo].self)
        ctx.client.setQueryData(["todos"], as: [Todo].self) { list in
            list?.map { var t = $0; if t.id == todo.id { t.done.toggle() }; return t }
        }
        return Snapshot(todos: before)                             // this is the `context`
    },
    onError: { _, _, snapshot, ctx in
        if let todos = snapshot?.todos { ctx.client.setQueryData(["todos"], todos) }
    },
    onSettled: { _, _, _, _, ctx in await ctx.client.invalidateQueries(["todos"]) }
)
```

Useful options: `mutationKey`, `retry`, `networkMode`, `scope` (same `scope` id = one at a time, in call order), `meta`.
Offline, a mutation waits (`isPaused`) and runs when the network returns.

## Infinite queries

```swift
static let feed = InfiniteQueryOptions<TodoPage, Int>(
    queryKey: ["todos", "paged"],
    initialPageParam: 1,
    getNextPageParam: { last, _, lastParam, _ in last.hasMore ? lastParam + 1 : nil },
    queryFn: { ctx in try await TodoAPI.shared.page(ctx.pageParam) }
)

struct Feed: View {
    @InfiniteQuery(TodoQueries.feed) var feed

    var body: some View {
        List {
            ForEach(feed.data?.pages.flatMap(\.items) ?? []) { Text($0.title) }
            if feed.hasNextPage {
                Button("More") { Task { await feed.fetchNextPage() } }.disabled(feed.isFetchingNextPage)
            }
        }
    }
}
```

Also available: `getPreviousPageParam`, `fetchPreviousPage()`, `maxPages`, `hasPreviousPage`. A refetch reloads every loaded page.
Infinite queries have no `select` yet.

## Invalidation and cache writes

```swift
await client.invalidateQueries(["todos"])
```

See [cache-api.md](cache-api.md) for every method. Get the client in a view with `@Environment(\.queryClient)` (it is optional).

## Prefetch

```swift
TodoRow(todo: todo).prefetchQuery(TodoQueries.detail(todo.id))   // starts when the view renders, if not cached
await client.prefetchQuery(TodoQueries.detail(id))               // from your own code
```

When the next screen uses `@Query` with the same options, it reads the cache. Pass the id, not the data.

## Use outside SwiftUI

`client.watch(options)` is an `AsyncSequence`. It subscribes on the first `next()` and unsubscribes when the loop ends.
Use it in an `@Observable` model:

```swift
@MainActor @Observable
final class TodosModel {
    private(set) var result: QueryResult<[Todo]> = .empty
    private let client: QueryClient
    private let adder: MutationObserver<Todo, String, Void>

    init(client: QueryClient) {
        self.client = client
        adder = MutationObserver(client: client, options: TodoMutations.add)
    }

    func run() async { for await next in client.watch(TodoQueries.list) { result = next } }
    func add(_ title: String) async throws { try await adder.mutateAsync(title) }
}

// In the view: .task { await model.run() }  (the task ends with the view)
```

You can also use `QueryObserver(client:options:)` and `subscribe(_:)`. It returns a `QuerySubscription`; call `cancel()` to stop.
For UIKit, `ApplicationFocusMonitor(focusManager:)` and `NetworkOnlineMonitor(onlineManager:)` feed the managers; keep a reference and call `cancel()` to stop them.

## Error handling

Any thrown `Error` is a failed fetch. Turn your API failures into errors inside the function.

```swift
enum APIError: Error { case http(Int) }

func get<T: Decodable & Sendable>(_ url: URL) async throws -> T {
    let (data, response) = try await URLSession.shared.data(from: url)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
        throw APIError.http((response as? HTTPURLResponse)?.statusCode ?? 0)
    }
    return try JSONDecoder().decode(T.self, from: data)
}

QueryOptions<[Todo]>(
    queryKey: ["todos"],
    queryFn: { _ in try await get(todosURL) },
    retry: .predicate { failures, error in
        if case APIError.http(let code) = error, (400..<500).contains(code) { return false }
        return failures < 3
    }
)
```

- Do not retry 4xx errors. Retry network errors and 5xx.
- Do not catch `CancellationError` in the function.
- `result.error` is `(any Error)?`. Map it to a message in the UI.
- An error after data keeps the data (`isError` is true and `data` is not nil).
- Log every query error in one place: `QueryClient(queryCacheConfig: QueryCacheConfig(onError: { error, query in log(error) }))`.

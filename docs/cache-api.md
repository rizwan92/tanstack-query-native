# Cache API

The `QueryClient` methods, Kotlin and Swift side by side. Kotlin imports `querynative.*`;
Swift imports `QueryNative`. Examples use a `todos` key. Behaviour numbers (B25 and so on) are in [SPEC.md](../SPEC.md).

## Filters

Most bulk methods take a filter. Every condition you give must hold.

| Field | Meaning |
|---|---|
| `queryKey` | Key to match. A prefix match by default. |
| `exact` | `true`: match only the equal key. |
| `type` | `Active` (has a watcher), `Inactive`, or `All` (default). Swift: `.active`, `.inactive`, `.all`. |
| `stale` | `true`: only stale queries. `false`: only fresh ones. |
| `fetchStatus` | Only queries with this fetch status. |
| `predicate` | Your own test of the query. |

```kotlin
QueryFilters(queryKey = queryKeyOf("todos"), type = QueryTypeFilter.Active, stale = true)
QueryFilters(predicate = { it.queryKey.parts.firstOrNull() == "todos" })
```

```swift
QueryFilters(queryKey: ["todos"], type: .active, stale: true)
QueryFilters(predicate: { $0.queryKey.parts.first == "todos" })
```

Mutations have `MutationFilters(mutationKey, exact, status, predicate)` in both languages.
Key matching is a deep partial match: a filter map matches when every entry of the filter matches.
Swift has a key shorthand for `invalidateQueries`, `refetchQueries`, `cancelQueries`, `removeQueries` and `resetQueries`. Kotlin has it for `invalidateQueries` and `cancelQueries` only; use `QueryFilters` for the rest.

## Read and write data

```kotlin
val todos: List<Todo>? = client.getQueryData<List<Todo>>(queryKeyOf("todos"))   // never fetches
val state = client.getQueryState<List<Todo>>(queryKeyOf("todos"))               // QueryState<T>?

client.setQueryData<List<Todo>>(queryKeyOf("todos")) { old -> old.orEmpty() + newTodo }
// returning null from the updater leaves the query unchanged

val pairs = client.getQueriesData(QueryFilters(queryKey = queryKeyOf("todos")))  // List<Pair<QueryKey, Any?>>
client.setQueriesData<List<Todo>>(QueryFilters(queryKey = queryKeyOf("todos"))) { old -> old?.filter { !it.done } }
```

```swift
let todos = client.getQueryData(["todos"], as: [Todo].self)                      // never fetches
let state = client.getQueryState(["todos"], as: [Todo].self)                     // QueryState<[Todo]>?

client.setQueryData(["todos"], as: [Todo].self) { old in (old ?? []) + [newTodo] }
client.setQueryData(["todos"], [newTodo])                                      // write a value (Swift only)

let pairs = client.getQueriesData(QueryFilters(queryKey: ["todos"]), as: [Todo].self)
client.setQueriesData(QueryFilters(queryKey: ["todos"]), as: [Todo].self) { old in old?.filter { !$0.done } }
```

`setQueryData` creates the query if it is missing, sets `status = success`, and clears the error and
`isInvalidated`. `setQueriesData` never creates queries. A key used with two data types is a programmer error.
Kotlin also has `updatedAt` on `setQueryData` to set the data age.

## Invalidate and refetch

```kotlin
client.invalidateQueries(queryKeyOf("todos"))                                    // suspend
client.invalidateQueries(QueryFilters(queryKey = queryKeyOf("todos")), refetchType = RefetchType.All)
client.refetchQueries(QueryFilters(type = QueryTypeFilter.Active, stale = true))
```

```swift
await client.invalidateQueries(["todos"])
await client.invalidateQueries(QueryFilters(queryKey: ["todos"]), refetchType: .all)
await client.refetchQueries(QueryFilters(type: .active, stale: true))
```

- `invalidateQueries` marks matches stale and refetches those chosen by `refetchType`: `Active` (default),
  `Inactive`, `All`, `None` (mark only). It returns when the refetches finish.
- `refetchQueries` refetches without marking stale. With no `type` it refetches active and inactive queries.
  Disabled queries, queries without a function and `static` queries with data are skipped.
- Both take `cancelRefetch` (default `true`). Errors are not thrown unless you ask: Kotlin `throwOnError = true`;
  Swift has a second overload `invalidateQueries(_:refetchType:throwOnError:)` that `throws`.

## Cancel, remove, reset

```kotlin
client.cancelQueries(queryKeyOf("todos"))                // not suspend
client.cancelQueries(QueryFilters(queryKey = queryKeyOf("todos")), revert = false)
client.removeQueries(QueryFilters(queryKey = queryKeyOf("todos")))
client.resetQueries(QueryFilters(queryKey = queryKeyOf("todos")))   // suspend
```

```swift
await client.cancelQueries(["todos"])                    // async
await client.cancelQueries(QueryFilters(queryKey: ["todos"]), revert: false)
client.removeQueries(QueryFilters(queryKey: ["todos"]))
await client.resetQueries(QueryFilters(queryKey: ["todos"]))
```

- `cancelQueries` stops running fetches. `revert = true` (default) returns to the state before the fetch.
  A cancel never leaves an error in the state.
- `removeQueries` deletes queries. A watcher attaches to a fresh query and fetches by the normal rules.
- `resetQueries` puts queries back to their initial state (`initialData` or pending) and refetches the active ones.

## One-off fetches

```kotlin
val todos = client.fetchQuery(TodoQueries.list(api))                 // cached if fresh, else fetch; throws on error
client.prefetchQuery(TodoQueries.list(api))                          // never throws, returns nothing
val cached = client.ensureQueryData(TodoQueries.list(api), revalidateIfStale = true) // any cached data, else fetch
val titles = client.fetchQuery(TodoQueries.list(api)) { list -> list.map { it.title } } // with select
```

```swift
let todos = try await client.fetchQuery(TodoQueries.list)
await client.prefetchQuery(TodoQueries.list)
let cached = try await client.ensureQueryData(TodoQueries.list, revalidateIfStale: true)
let titles = try await client.fetchQuery(TodoQueries.list, select: { $0.map(\.title) })
```

These do not retry unless the options set `retry`. `enabled` is ignored. Infinite versions:
`fetchInfiniteQuery`, `prefetchInfiniteQuery`, `ensureInfiniteQueryData`. Kotlin sets how many pages to load with
`InfiniteQueryOptions(pages = N)`; Swift passes `pages: N` to the call.

## Defaults

```kotlin
client.setQueryDefaults(queryKeyOf("todos"), QueryDefaults(staleTime = StaleTime(5.minutes)))
client.getQueryDefaults(queryKeyOf("todos"))
client.setMutationDefaults(queryKeyOf("addTodo"), MutationOptions<Todo, String, Unit> { api.add(it) })
```

```swift
client.setQueryDefaults(["todos"], QueryDefaults(staleTime: .minutes(5)))
client.getQueryDefaults(["todos"])
client.setMutationDefaults(["addTodo"], MutationDefaults(retry: 2))
```

Precedence, lowest first: client `defaultOptions`, matching `setQueryDefaults` (in the order you set them), the options of the call.
A query function can come from the defaults, so `QueryOptions(key)` with no function works.

## Counts and mutation state

```kotlin
val fetching: Int = client.isFetching(QueryFilters(queryKey = queryKeyOf("todos")))
val mutating: Int = client.isMutating()
val flow: Flow<Int> = client.watchIsFetching()
client.mutationState(MutationFilters(status = MutationStatus.Pending))       // List<MutationState<*, *, *>>
```

```swift
let fetching = client.isFetching(QueryFilters(queryKey: ["todos"]))
let mutating = client.isMutating()
let stream: QueryStream<Int> = client.watchIsFetching()
client.mutationState(MutationFilters(status: .pending))                      // [AnyMutationState]
```

In UI: Compose `rememberIsFetching`, `rememberIsMutating`, `rememberMutationState`; SwiftUI `@IsFetching`, `@IsMutating`, `@MutationStates`.
`isMutating` counts pending mutations only.

## Other

- `client.clear()` removes every query and mutation. Call it on logout.
- `client.resumePausedMutations()` runs paused mutations now if online. Kotlin: fire and forget. Swift: `async`.
- `client.queryCache` and `client.mutationCache` give `find`, `findAll`, `getAll`, `build`, `remove`, `clear` and
  `subscribe` (events such as added, removed, updated).
- Observe many queries: Compose `rememberQueries`, SwiftUI `@Queries`, or `client.watchQueries(...)`.
- `client.mount()` and `client.unmount()` start and stop listening to focus and network. The client mounts itself when created.

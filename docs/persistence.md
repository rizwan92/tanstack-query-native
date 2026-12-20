# Persistence and streamed queries

Persistence saves the cache so the app can show data at once after a restart, even offline.
Names are the same on both platforms unless noted. Behaviour: SPEC §15 and §16.

## Dehydrate and hydrate

`dehydrate` copies the cache into a `DehydratedState` (queries and mutations). `hydrate` puts one back.

```kotlin
val state = dehydrate(client, DehydrateOptions(shouldDehydrateQuery = { it.queryKey.parts.firstOrNull() == "todos" }))
hydrate(otherClient, state)
```

```swift
let state = dehydrate(client, options: DehydrateOptions(shouldDehydrateQuery: { $0.queryKey.parts.first == "todos" }))
hydrate(otherClient, state)
```

- By default only `success` queries and only **paused** mutations are included.
- `DehydrateOptions`: `shouldDehydrateQuery`, `shouldDehydrateMutation`, `serializeData`.
  `HydrateOptions`: `queries` (defaults for created queries, for example `gcTime`), `mutations`, `deserializeData`.
  Client-wide versions live in `DefaultOptions(dehydrate:, hydrate:)`.
- A query that is already in the cache keeps its data if that data is newer. Hydrated queries are `idle`:
  a fetch that was running is not restored. An infinite query stays infinite.
- Paused mutations come back paused. They run on `resumePausedMutations()` or when the network returns.
  They need a function: register one with `setMutationDefaults` for the same `mutationKey`.

## Save the cache to disk

`persistQueryClient` restores the saved cache when called, then saves after cache changes (at most once per
second by default). While it restores, watchers do not fetch (`isRestoring`). When it ends they fetch by the normal rules.

You need two things: a **persister** (where the text goes) and a **codec** (how the cache becomes text).
The library does not know your data types, so you give the codec.

### Android

```kotlin
val codec = JsonDehydratedStateCodec(
    encodeValue = { value, key ->
        if (key?.parts?.firstOrNull() == "todos" && value is List<*>) value.map { (it as Todo).toMap() } else value
    },
    decodeValue = { value, key ->
        if (key?.parts?.firstOrNull() == "todos") (value as List<*>).map { Todo.fromMap(it as Map<*, *>) } else value
    },
)
val persister = FilePersister(File(filesDir, "query-cache.json"), codec)

val handle = persistQueryClient(queryClient, persister, maxAge = 12.hours, buster = BuildConfig.VERSION_NAME)
// optional, from a coroutine: wait for the restore, then run saved mutations
handle.restored.await()
queryClient.resumePausedMutations()
```

`toMap()` returns a `Map<String, Any?>`. Keys, `meta`, and the values after `encodeValue` must be JSON-like:
`String`, numbers, `Boolean`, `null`, `List`, `Map<String, *>`. When read back, integers are `Long` and other numbers `Double`.
Errors are stored as their message only (`RestoredError`).

`handle.unsubscribe()` stops saving. `handle.restored` is a `Deferred<Boolean>` (true when a snapshot was used).
If the restore fails, the error goes to the client's `errorHandler` and saving starts anyway.
In Compose, `rememberIsRestoring()` is true while restoring.

### iOS

```swift
var codec = JSONDehydratedStateCodec()
codec.register(["todos"], as: [Todo].self)                 // Todo: Codable & Sendable
codec.registerMutation(["addTodo"], variables: String.self, data: Todo.self)

let persisted = persistQueryClient(
    client, persister: FilePersister(url: cacheURL, codec: codec), maxAge: .minutes(12 * 60), buster: "v2"
)
await persisted.restored()
await client.resumePausedMutations()
```

Queries and mutations with no registered type are left out of the saved text.
`persisted.save()` saves now. `persisted.cancel()` stops saving. A snapshot that cannot be read is deleted.
`client.isRestoring` is observable from SwiftUI.

### Persister, maxAge, buster

- `maxAge` (default 24 hours): an older snapshot is deleted instead of restored.
- `buster` (default empty): a snapshot saved with a different string is deleted. Change it when your data types change.
- `Persister` is an interface with `persist`, `restore` and `remove`. Built in: `InMemoryPersister` (tests) and
  `FilePersister` (writes a temp file, then replaces the real one). Write your own for DataStore, a database or the keychain.
- Lower-level calls: `persistQueryClientRestore`, `persistQueryClientSave`, and on Kotlin `persistQueryClientSubscribe`.

## The `persister` query option

A different thing from the whole-cache persister above. A query option `persister` wraps the query function,
for example to read one query from your own storage first:

```kotlin
persister = { queryFn, context, query -> storage.read(query.queryHash) ?: queryFn(context).also { storage.write(query.queryHash, it) } }
```

```swift
persister: { queryFn, context in try await queryFn(context) }   // read or write your storage around this call
```

When it is set, `networkMode` defaults to `offlineFirst`, so the stored value is read even offline.

## Streamed queries

`streamedQuery` turns a stream into a query function. Kotlin uses `Flow`; Swift uses `AsyncSequence`.
The data is a list of chunks. It is written to the cache after every chunk. The query stays `fetching` until the
stream ends. An error in the stream is the query error.

```kotlin
QueryOptions(queryKeyOf("chat", id), queryFn = streamedQuery { api.messages(id) })       // api.messages returns Flow<Message>
```

```swift
QueryOptions<[Message]>(queryKey: QueryKey("chat", id), queryFn: streamedQuery(streamFn: { _ in api.messages(id) }))
```

Fold chunks into your own value with a reducer:

```kotlin
queryFn = streamedQuery(initialValue = 0, reducer = { sum, n: Int -> sum + n }) { numbers() }
```

```swift
queryFn: streamedQuery(streamFn: { _ in numbers() }, reducer: { sum, n in sum + n }, initialValue: 0)
```

`refetchMode` says what a refetch does with the old data:

| Mode | Kotlin / Swift | Effect |
|---|---|---|
| Reset (default) | `StreamRefetchMode.Reset` / `.reset` | Clear the data and fill it again. |
| Append | `StreamRefetchMode.Append` / `.append` | Keep the data and add new chunks. |
| Replace | `StreamRefetchMode.Replace` / `.replace` | Show the old data until the stream ends, then swap. |

Cancelling stops collecting. The chunks received so far stay. With `cancelOnUnsubscribe = true`, leaving the screen stops the stream.

## Not yet

- A fine-grained persister that stores each query separately (`createQueryPersister`).
- A hydration boundary view (`HydrationBoundary`) for Compose and SwiftUI.
- Persisting pending queries as promises: not applicable on native.

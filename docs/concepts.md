# Concepts

This page is the same on Android and iOS. The library keeps a cache of **server data**. You say what
data you need (a key and a function that fetches it). The library fetches it, stores it, shares it
between screens and keeps it up to date.

## Query keys

A query key names one cache entry. It is a list of parts: strings, numbers, booleans, null, lists and maps.

| Kotlin | Swift |
|---|---|
| `queryKeyOf("todos")` | `["todos"]` |
| `queryKeyOf("todos", 42)` | `QueryKey("todos", 42)` |
| `queryKeyOf("todos", mapOf("done" to false))` | `["todos", ["done": false]]` |

- Two screens that use an equal key share one entry and one fetch.
- Put every input of the fetch in the key. If the function reads `userId`, `userId` is in the key.
- Map parts compare by content. The order of map entries does not matter.
- A key works as a prefix when you filter. `["todos"]` matches `["todos"]`, `["todos", 42]` and
  `["todos", 42, "comments"]`. Pass `exact = true` (Swift: `exact: true`) to match only the equal key.

## Stale and fresh

Data is **fresh** for `staleTime` after it was written. Then it is **stale**. Stale data is still shown.
It is refetched the next time a trigger fires.

- `staleTime` is `0` by default, so data is stale at once. Every new screen that uses it refetches in the background.
- A longer `staleTime` means fewer requests. Use it for data that changes rarely.
- `Infinite` means the data is stale only after you invalidate it. `Static` means it is never stale.
- Invalidated data is stale, whatever its age.

## gcTime

When the last screen that watches a query goes away, the query becomes **inactive**. It stays in the
cache for `gcTime` (default 5 minutes), then it is removed. If a screen watches it again before that,
the old data is shown at once.

`gcTime` and `staleTime` are different. `staleTime` says when to refetch. `gcTime` says when to forget.

## status and fetchStatus

A query has two independent states.

| Field | Values | Meaning |
|---|---|---|
| `status` | `pending`, `success`, `error` | Do we have data? |
| `fetchStatus` | `fetching`, `paused`, `idle` | Is the function running? |

Common mixes:

- `pending` + `fetching`: first load (`isLoading`).
- `success` + `fetching`: background refetch (`isRefetching`). The old data stays on screen.
- `pending` + `paused`: first load is waiting for the network.
- `error` with `data`: a refetch failed. The last good data is kept.

Show a spinner for `isLoading`. Show a thin progress bar for `isFetching`. Show an error view when
`isError` and there is no data.

## What starts a fetch

A watched, enabled query fetches when:

1. **Mount.** A screen starts watching it and the data is stale (or missing).
2. **Focus.** The app comes to the foreground and the data is stale.
3. **Reconnect.** The network comes back and the data is stale.
4. **Interval.** `refetchInterval` is set. It polls while the query is watched and the app is in the foreground.
5. **You ask.** `refetch()`, `invalidateQueries`, `refetchQueries`.

Each of the first three has a setting: refetch if stale (default), always, or never.
`enabled = false` stops all automatic fetches. `refetch()` still works.

## Deduplication

While a fetch for a key is running, another request for the same key joins it. There is one function
call and everyone gets the same result. Mutations are not deduplicated.

## Retries

A failing query function is retried 3 times by default. The delay is 1 s, 2 s, 4 s and so on, up to 30 s.
The error is shown only after the last try. `failureCount` and `failureReason` update after each try.

- Change it with `retry` and `retryDelay`.
- Mutations do not retry by default.
- `fetchQuery`, `prefetchQuery` and `ensureQueryData` do not retry by default.
- While offline (or the app is in the background), a retry waits and continues when the network or
  focus returns.

## Cancellation

- Leaving a screen does **not** cancel a running fetch. It finishes and the result is cached.
  No more retries start. Set `cancelOnUnsubscribe = true` to cancel the running attempt too.
- `cancelQueries(filter)` cancels running fetches. A query with data goes back to that data, `idle`.
  A query without data goes back to `pending` + `idle`. A cancel is never shown as an error.
- A refetch with `cancelRefetch = true` (the default for `refetch()` and invalidation) cancels the
  running fetch and starts a new one. With `false` it joins the running one.
- Your function is cancelled with the platform's own tools: a coroutine `Job` on Kotlin, a `Task` on Swift.
  Do not swallow the cancellation error in your function.

## Network mode

- `online` (default): offline fetches pause and continue on reconnect.
- `always`: ignore the network state.
- `offlineFirst`: the first try runs even offline, retries pause. Use it when the function reads local storage.

## Invalidation

`invalidateQueries(filter)` marks matching queries stale and refetches the ones that are watched.
It returns when those refetches finish. Use it after a mutation: the data on the server changed, so
every list that shows it should reload.

Inactive matching queries are marked stale only. They refetch the next time a screen watches them.

## Optimistic updates

Update the screen before the server answers, and undo it if the request fails. In a mutation:

1. `onMutate`: cancel running fetches of the list, save the old data, write the new data with
   `setQueryData`. Return the old data. It becomes the `context`.
2. `onError`: write the `context` back.
3. `onSettled`: `invalidateQueries` so the cache matches the server.

Every screen that watches the key sees each write. The full code is in [android.md](android.md#mutations)
and [ios.md](ios.md#mutations).

## One cache, many screens

Two screens that show the same data should not pass it to each other as a parameter. Pass the id. The
second screen watches the same key and reads the cache. If the data is fresh, there is no request.

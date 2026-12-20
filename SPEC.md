# tanstack-query-native — specification (v0.1)

One behaviour, two native libraries: **Kotlin** (`kotlin/`) and **Swift** (`Package.swift`, `swift/`).
Both follow this file. API names are the same on both sides, written in each language's style.
Every numbered behaviour (`B01`…) has a unit test with that id in its name on **both** sides
(Kotlin `fun B01_sameKeySharesOneEntry()`, Swift `func test_B01_sameKeySharesOneEntry()`).
That shared list is the conformance suite: a change to behaviour changes this file first.

The mental model comes from [TanStack Query](https://tanstack.com/query) (MIT). No TanStack source
is copied; this is a clean re-implementation from the documented behaviour.

## 0. Principles

- **Server state, not app state.** The library owns a cache of data that lives on a server: fetching,
  caching, sharing, refetching, cancelling, writing (mutations) and invalidating it.
- **Bring your own fetch.** A query function is any `suspend` (Kotlin) / `async throws` (Swift)
  function. Retrofit, Ktor, OkHttp, URLSession, Alamofire, GraphQL, a database: all work.
- **No architecture required.** The core has no UI, Android or SwiftUI code. Adapters are thin:
  `query-compose` (Jetpack Compose) and `QueryNativeSwiftUI` (SwiftUI). MVVM, MVI, TCA, Clean,
  VIPER or no pattern at all can use the core directly.
- **Reactive.** Every entry is observable. When any code writes an entry (fetch, `setQueryData`,
  mutation, invalidation), every observer of that key gets the new state.
- **Testable.** Time is injected (`QueryClock`), focus and network are injected
  (`FocusManager`, `OnlineManager`). Tests never sleep in real time.

## 1. Words

| Word | Meaning |
|---|---|
| Query | A cached entry for one key: its data, error and status. |
| Query key | A list of parts that names one entry, e.g. `["activity", 42]`. |
| Query function | The function that fetches the data for a key. |
| Observer | Something watching one query (a screen, a ViewModel, a test). |
| Active query | A query with at least one observer. |
| Inactive query | A query with no observers; it is removed after `gcTime`. |
| Stale | Data older than `staleTime`, or invalidated. Stale data is still shown; it is refetched on the next trigger. |
| Mutation | A write to the server (POST/PUT/PATCH/DELETE) with life-cycle hooks. |
| Invalidate | Mark matching queries stale and refetch the active ones. |

## 2. Query key

- A key is an ordered list of parts. Allowed parts: string, integer, double, boolean, null, a list of
  parts, a map of string to parts. Kotlin: `QueryKey(vararg parts: Any?)` / `queryKeyOf(...)`;
  Swift: `QueryKey` (`Hashable`, `Sendable`, `ExpressibleByArrayLiteral`) of `QueryKeyPart`.
- Two keys are equal when their parts are equal. Map parts compare by content, key order does not matter.
- **Prefix match:** `["activity"]` matches `["activity"]`, `["activity", 42]`, `["activity", 42, "photos"]`.
  `exact = true` matches only the equal key.

## 3. Query state

Stored per query:

| Field | Meaning |
|---|---|
| `data` | Last successful data, or null/nil. Kept when a later fetch fails. |
| `dataUpdatedAt` | Clock time (ms) of the last data write; 0 if none. |
| `error` | Last error, or null/nil. Cleared by a successful fetch or `setQueryData`. |
| `errorUpdatedAt` | Clock time (ms) of the last error; 0 if none. |
| `failureCount` | Failed attempts in the current fetch (reset to 0 when a fetch starts and on success). |
| `failureReason` | Error of the last failed attempt in the current fetch. |
| `status` | `pending` (no data yet), `success`, `error`. |
| `fetchStatus` | `fetching`, `paused` (wants to fetch but offline), `idle`. |
| `isInvalidated` | Set by `invalidateQueries` and by a failed fetch (D28); cleared by a successful fetch or a data write. |

Result seen by an observer (`QueryResult`) adds derived flags:
`isPending`, `isSuccess`, `isError`, `isFetching`, `isPaused`,
`isLoading = isPending && isFetching`, `isRefetching = isFetching && !isPending`,
`isStale`, `isPlaceholderData`, `isFetched` (at least one fetch finished), plus `refetch()`.

`status` and `fetchStatus` are independent: `success` + `fetching` is a background refetch;
`pending` + `paused` is a first load waiting for the network.

## 4. Query options

| Option | Default | Meaning |
|---|---|---|
| `queryKey` | required | The key. |
| `queryFn` | required (or from defaults) | `(QueryFunctionContext) -> T`. Context has `queryKey`, and for infinite queries `pageParam` and `direction`. Cancellation is the platform's own (coroutine `Job` / `Task`). |
| `staleTime` | 0 | Data younger than this is fresh: triggers do not refetch it. `Infinite` = never stale by time. |
| `gcTime` | 5 min | How long an inactive query stays in the cache. `Infinite` = never removed. |
| `enabled` | true | false: never fetches automatically; `refetch()` still works. |
| `retry` | 3 | Number of retries, or a predicate `(failureCount, error) -> Bool`. 0 = no retry. |
| `retryDelay` | `min(1000 * 2^attempt, 30000)` ms | Delay before retry `attempt` (0-based), or a function. |
| `refetchOnMount` | true | `true`: refetch if stale when an observer subscribes. `always`: always refetch. `false`: never. |
| `refetchOnFocus` | true | Same three values, when the app comes to the foreground. |
| `refetchOnReconnect` | true | Same three values, when the network comes back. |
| `refetchInterval` | off | Poll every N ms while the query has observers. |
| `initialData` | none | Put into the cache as real data if the query has none (counts as success). With `initialDataUpdatedAt` its age. |
| `placeholderData` | none | Shown to the observer while pending; never written to the cache. `isPlaceholderData = true`. A function form receives the previous data of this observer (keep-previous-data). |
| `select` | identity | Observer-level transform of `data`. The cache keeps the raw data. |
| `networkMode` | `online` | `online`: if offline, fetches pause (`fetchStatus = paused`) and continue on reconnect. `always`: ignore the network state. |

`setQueryDefaults(prefixKey, options)` sets defaults (including `queryFn`) for every query whose key
starts with `prefixKey`. Precedence: client defaults < matching query defaults (in registration order) < options passed to the call.

## 5. Query behaviours

**Cache and sharing**
- B01 Same key shares one entry: two observers of an equal key see one query and one fetch.
- B02 Deduplication: while a fetch for a key runs, another fetch request for that key joins it (same result), it does not start a second function call.
- B03 Every write to a query (fetch result, error, `setQueryData`, invalidation, reset, removal) is delivered to all observers of that key.
- B04 Observers are notified only when their result changes (structural equality); equal data does not emit again.

**Fetch, status and staleness**
- B05 First observer of an empty query: `pending` + `fetching` (`isLoading`), then `success` with data, `fetchStatus = idle`.
- B06 Error with no data: `status = error`, `error` set, `data` null. Error after data: data kept, `status = error`, `error` set.
- B07 Retry: a failing function is retried `retry` times with `retryDelay`; `failureCount`/`failureReason` update after each failed attempt; the error is surfaced only after the last attempt.
- B08 Staleness: data is stale when `now - dataUpdatedAt >= staleTime` or `isInvalidated`. With `staleTime = Infinite` only invalidation makes it stale. A query with no observers is stale only when it has no data or is invalidated (D32).
- B09 Refetch on mount: a new observer refetches stale data (`refetchOnMount = true`), always (`always`), never (`false`). Fresh data is not refetched.
- B10 Refetch on focus and reconnect follow the same rule, for active queries only.
- B11 `enabled = false` never fetches by itself; `refetch()` fetches.
- B12 `refetchInterval` polls while the query has at least one observer and stops when it has none.
- B13 Background refetch keeps showing the old data (`isRefetching = true`), then swaps to the new data.

**Lifetime and cancellation**
- B14 Garbage collection: when the last observer leaves, the query is removed after `gcTime`. A new observer before then keeps it (and cancels the timer).
- B15 Leaving does not cancel: when the last observer leaves during a fetch, the fetch finishes and its result is cached.
- B16 `cancelQueries(filter)` cancels running fetches. A query that had data returns to its previous state (data kept, `fetchStatus = idle`, no error). A query with no data returns to `pending` + `idle`. Cancellation is never reported as an error.
- B17 A refetch with `cancelRefetch = true` (the default for `refetch()` and invalidation) cancels a running fetch and starts a new one; with `false` it joins the running fetch.

**Network**
- B18 `networkMode = online` and offline: a fetch does not start; `fetchStatus = paused`. On reconnect it starts. A fetch that fails while offline pauses its retries and continues on reconnect.

**Options on the observer**
- B19 `initialData` fills an empty query as success data; it is not refetched while fresh by `initialDataUpdatedAt` + `staleTime`.
- B20 `placeholderData` is shown while pending with `isPlaceholderData = true`; the cache is not written; the function form receives the observer's previous data (keep previous data while the key changes).
- B21 `select` transforms data per observer; two observers of one key with different `select` share one fetch.
- B22 Changing an observer's options to a new key moves it to that query (subscribe new, unsubscribe old) and applies the mount rule.
- B23 `setQueryDefaults` gives defaults by key prefix, including `queryFn`.

**Client methods**
- B24 `getQueryData(key)` returns the cached data or null/nil without fetching.
- B25 `setQueryData(key, updater)` writes data now (creates the query if missing), sets `status = success`, `dataUpdatedAt = now`, clears `isInvalidated` and `error`; the updater gets the old data; returning null/nil leaves the query unchanged.
- B26 `fetchQuery(options)` returns cached data if fresh, else fetches (deduplicated) and returns the result or throws. `prefetchQuery` is the same but never throws and returns nothing. `ensureQueryData` returns cached data if any (fresh or not), else fetches.
- B27 `invalidateQueries(filter)` marks matching queries invalidated and refetches the matching **active** ones (`refetchType`: `active` default, `inactive`, `all`, `none`). It returns/suspends until those refetches finish.
- B28 `refetchQueries(filter)` refetches matching queries (active by default) without marking them invalidated.
- B29 `removeQueries(filter)` removes matching queries from the cache (observers then see a fresh `pending` query on their next read/subscription).
- B30 `resetQueries(filter)` puts matching queries back to their initial state (initialData or pending) and refetches the active ones.
- B31 Filters: `queryKey` (prefix by default), `exact`, `type` (`active`, `inactive`, `all`), `stale` (true/false), `predicate(query)`. All given conditions must hold.
- B32 `isFetching(filter)` and `isMutating(filter)` return counts and are observable.

## 6. Infinite queries

Options add: `initialPageParam`, `getNextPageParam(lastPage, allPages, lastPageParam, allPageParams) -> param?`,
optional `getPreviousPageParam(firstPage, allPages, firstPageParam, allPageParams) -> param?`, optional `maxPages`.
Data is `InfiniteData(pages, pageParams)`. Result adds `fetchNextPage()`, `fetchPreviousPage()`,
`hasNextPage`, `hasPreviousPage`, `isFetchingNextPage`, `isFetchingPreviousPage`,
`isFetchNextPageError`, `isFetchPreviousPageError`.

- B33 First fetch loads one page with `initialPageParam`.
- B34 `fetchNextPage()` appends the page fetched with `getNextPageParam(...)`; `hasNextPage` is false when it returns null/nil; `fetchPreviousPage()` prepends.
- B35 A refetch (stale, invalidation, `refetch()`) refetches every loaded page in order, starting from the first param and recomputing each next param from the fresh pages; it stops early if a next param becomes null/nil.
- B36 `maxPages` keeps at most that many pages; fetching beyond drops pages from the other end.
- B37 `fetchNextPage()` while a fetch is already running is ignored (no duplicate page).

## 7. Mutations

Options: `mutationFn(variables) -> TData`, `mutationKey` (optional), `onMutate(variables) -> context`,
`onSuccess(data, variables, context)`, `onError(error, variables, context)`,
`onSettled(data?, error?, variables, context)`, `retry` (default **0**), `retryDelay`, `networkMode` (default `online`),
`scope` (id string, optional). Hooks may be `suspend` / `async`.

State: `status` (`idle`, `pending`, `success`, `error`), `data`, `error`, `variables`, `context`,
`failureCount`, `failureReason`, `isPaused`, `submittedAt`. Observer gives `mutate(variables, callbacks?)`
(fire and forget, errors only reported), `mutateAsync(variables)` (returns or throws) and `reset()`.

- B38 Order: `onMutate` → function → `onSuccess` or `onError` → `onSettled`, option hooks first, then the per-call hooks passed to `mutate`. The value returned by `onMutate` is passed as `context` to the others (optimistic update + rollback).
- B39 `onMutate` can write the cache with `setQueryData` before the request; `onError` can restore it from `context`; observers see each write (B03).
- B40 A hook that awaits `invalidateQueries` delays the mutation's `success` until the refetch finishes.
- B41 Mutations are not deduplicated: two `mutate` calls run two functions.
- B42 Mutations with the same `scope` id run one at a time, in call order; others wait (`isPaused = true` while waiting). No scope = run in parallel.
- B43 Offline with `networkMode = online`: the mutation waits paused (`isPaused = true`, `status = pending`) and runs on reconnect. `resumePausedMutations()` runs them now if online; offline they stay paused (D33).
- B44 Per-call callbacks of `mutate` run only for the latest call of that observer; option hooks run for every call.
- B45 `setMutationDefaults(mutationKey, options)` gives defaults by mutation key prefix.
- B46 `reset()` puts the observer back to `idle` and clears its data and error.

## 8. Client, managers and clock

- `QueryClient(defaultOptions, clock, focusManager, onlineManager, scope?)`. One client per app is the normal use.
- `FocusManager`: `isFocused`, `setFocused(Bool)`, observable. Core default: always focused.
  Adapters wire the platform: Android `ProcessLifecycleOwner`; iOS `UIApplication` / `scenePhase`.
- `OnlineManager`: `isOnline`, `setOnline(Bool)`, observable. Core default: always online.
  Adapters wire the platform: Android `ConnectivityManager`; iOS `NWPathMonitor`.
- `QueryClock`: `now()` in ms and `sleep(ms)`. Tests use a manual test clock.
- `clear()` removes every query and mutation.
- `mount()` / `unmount()` start and stop listening to the managers.

## 9. Threading

- **Kotlin:** the client is safe to call from any thread. Cache state lives in `StateFlow`s and is
  updated atomically; timers and fetches run in the client's `CoroutineScope` (default
  `SupervisorJob() + Dispatchers.Default`); observers collect a `Flow<QueryResult<T>>` that subscribes on
  collection and unsubscribes on cancellation. The query function runs in the caller's chosen context
  (`withContext` inside the function if needed).
- **Swift:** `QueryClient`, `Query` and observers are `@MainActor` (state is read by UI). Query and
  mutation functions are `@Sendable async throws` and run off the main actor. Data types are `Sendable`.
  Strict concurrency (Swift 6 language mode) with no warnings.

## 10. Settled details

Where §1–§9 left room, both libraries do this (TanStack's behaviour unless a reason is given).

- D01 **Retry counting.** `retry = n` means n retries (n + 1 attempts). The predicate gets
  `failureCount` = failures before this one (0 on the first failure). `retryDelay(attempt)` is 0-based.
  `failureCount`/`failureReason` in the state update after every failed attempt, the last one included.
- D02 **Change detection (B04).** An observer emits only when its result changes, comparing every field
  except `dataUpdatedAt` (and `errorUpdatedAt` when the error is the same). Data compares with `==`
  (Swift: when the runtime type is `Equatable`; otherwise every write counts as a change). A refetch
  that returns equal data emits for the `fetchStatus` change only.
- D03 **Removed query (B29).** Observers of a removed query attach to a fresh query (initialData or
  `pending`) and apply the mount rule, so an enabled observer refetches.
- D04 **`isFetched`** = data or an error was written at least once (`dataUpdateCount > 0 || errorUpdateCount > 0`);
  `setQueryData` counts.
- D05 **Mutation order.** option `onMutate` → function → option `onSuccess`/`onError` → option
  `onSettled` → state becomes `success`/`error` → per-call `onSuccess`/`onError` → per-call `onSettled`.
  `onMutate` runs at once, before waiting for the scope or the network. A throwing option hook sends the
  mutation down the error path (a throwing `onMutate` gives a nil context). A throwing per-call hook is
  ignored (it never crashes the app).
- D06 **Polling (B12)** runs only while the app is focused and the query has an enabled observer.
- D07 **`gcTime`.** A query keeps the largest `gcTime` it has been given. If it expires during a fetch,
  removal waits until the fetch ends.
- D08 **Managers.** The client listens to its focus and online managers from creation; `mount()` and
  `unmount()` are idempotent (start/stop listening).
- D09 **Missing query function** is a query error (`missingQueryFunction`), not a crash.
- D10 **Fetch start without data** sets `status = pending` and clears the error; with data the status is kept.
- D11 **`initialData`** fills any query that has no data, even while a fetch is running.
- D12 **Infinite paging (B37).** `fetchNextPage()`/`fetchPreviousPage()` do nothing while any fetch of the
  query runs (paused included). With no pages, `fetchNextPage()` loads the first page (D29).
- D13 **Imperative fetches.** `fetchQuery`, `prefetchQuery` and `ensureQueryData` default to `retry = 0`
  unless the options or query defaults set it.
- D14 **Cancel (B16, B17).** Cancelling keeps the current data (writes made during the fetch survive).
  `cancelRefetch` also cancels a first load; callers waiting on a cancelled fetch get the replacing
  fetch's result, or a cancellation error if there is none.
- D15 **Type mismatch.** Using one key with two data types is a programmer error (crash). `getQueryData`
  with the wrong type returns null/nil.
- D16 **`select`** is passed to the observer (`watch`, `QueryObserver`, `rememberQuery`, `@Query`), not
  stored in `QueryOptions`. Infinite queries have no `select` in v0.1.
- D17 **Placeholder data** reports `status = success` (`isPending = false`, `isPlaceholderData = true`).

Settled from the TanStack test comparison (`conformance/`). TanStack's behaviour wins unless a native
reason is given.

- D18 **Key matching is a deep partial match.** A filter key matches a query key when each filter part
  matches the part at the same position; a map part matches when every entry of the filter map matches
  (the query map may have more entries); lists match element by element. Equality of whole keys (B01) is unchanged.
- D19 **`maxPages = 0` or unset means no limit.**
- D20 **Leaving stops retries.** When the last observer leaves, the current attempt finishes (B15) but
  no further retry starts; the query keeps its last state. A new observer refetches by the mount rule.
  Opt-in `cancelOnUnsubscribe = true` cancels the running attempt too (and the query then reverts as B16).
- D21 **A throwing option hook in the error path** (`onError`, `onSettled`) keeps the original mutation
  error; the hook's error is reported to the client's error handler, not to the caller.
- D22 **`setOptions` on a mutation observer** applies the new hooks to a mutation that is still running.
  Changing its `mutationKey` resets the observer to `idle`.
- D23 **Listeners are a set.** Adding the same listener twice registers it once.
- D24 **`refetchQueries()` with no `type`** refetches active and inactive queries (disabled ones and
  ones without a query function are skipped).
- D25 **Cancel returns old data.** A `fetchQuery` caller whose fetch is cancelled with revert gets the
  previous data if the query had any; with no data it gets a cancellation error (D14 otherwise unchanged).
- D26 **Reconnect order.** On reconnect, paused mutations resume first; queries refetch after they settle.
- D27 **A disabled observer is never stale** (`isStale = false`) and schedules no stale or interval timers.
- D28 **A failed background refetch makes the data stale**, so the next trigger refetches it even within `staleTime`.
- D29 **`fetchNextPage()` on a query with no pages** fetches the first page (replaces the first half of D12).
- D30 **Kept native differences:** `mount()`/`unmount()` stay idempotent (D08, one client per app);
  null/nil is never data (Kotlin `T : Any`, Swift optionals); per-call `mutate` hooks run even with no
  subscriber (fire-and-forget is the native use); time comes from `QueryClock`, not a timeout provider;
  a plain cancel never leaves a `CancelledError` in the state.
- D31 **Unsubscribe and resubscribe during one fetch** reuse that fetch (one function call).
- D32 **Staleness without observers** (filters, `invalidateQueries`, `refetchQueries`): stale = no data or
  `isInvalidated`. With observers, stale if any enabled observer's `staleTime` says so.
- D33 **`resumePausedMutations()` offline** leaves them paused; they run on reconnect.
- D34 **Kept native difference:** an observer whose query was removed and collected attaches to the entry
  now in the cache and applies the mount rule (TanStack can reuse the dead instance and skip the fetch).

## 12. Wave 2: options (TanStack parity)

Same names on both platforms (Kotlin style / Swift style). Each item gets a `W2_xx` test on both
platforms, and every TanStack row that needed it is ported (`TQ_<file>_<row>_…`).

- W2-01 **`staleTime`** is a duration, `static`, or a function of the query returning a duration.
  `static` = never stale, even after `invalidateQueries`; `refetchQueries` skips it; a static query with
  no data or with an error still fetches. `Infinite` stays "stale only by invalidation".
- W2-02 **Function options.** `enabled`, `refetchOnMount`, `refetchOnFocus`, `refetchOnReconnect`,
  `refetchInterval`, `initialData`, `initialDataUpdatedAt` accept a value or a function of the query.
  Functions are evaluated each time the option is checked (`initialData` once, when it is used).
- W2-03 **`skipToken`** (Kotlin `skipToken` object, Swift `.skip`) as the query function: the query never
  fetches by itself, nor on invalidate/reset/refetch; `fetchQuery` returns fresh or static cached data,
  otherwise fails with `missingQueryFunction` (the query goes to error, keeping its data). Function forms
  of `initialData`/`initialDataUpdatedAt` take no arguments.
- W2-04 **`select` errors and memoisation.** A throwing `select` makes the observer result `error`
  (status `error`, the last good selected data kept); it recovers when select or data changes.
  `select` re-runs only when the data or the select function changed.
  `fetchQuery(options, select)` applies a select to the returned data (cache keeps raw data).
- W2-05 **`throwOnError`** option (Boolean or `(error, query) -> Boolean`) and `refetch(throwOnError = true)`:
  the option only feeds `shouldThrowError` for adapters; `refetch`, `refetchQueries`, `invalidateQueries`
  and `resetQueries` throw only when the call passes `throwOnError = true`.
- W2-06 **`meta`** (`Map<String, Any?>` / `[String: any Sendable]`) on query and mutation options and
  defaults; readable as `query.meta` / `mutation.meta`. The query function context carries `client`,
  `queryKey`, `meta` (and `pageParam`, `direction` for infinite); the mutation function and hooks get
  a context with `client`, `meta`, `mutationKey`.
- W2-07 **`networkMode = offlineFirst`**: the first attempt runs even offline; retries pause until online.
- W2-08 **Retries pause while unfocused** (like offline) and continue on focus. A cancelled retry never pauses.
- W2-09 **`retry = always`** (infinite retries) as a preset next to a count and a predicate.
- W2-10 **`retryOnMount`** (default true): false = a new observer does not refetch a query in `error`.
- W2-11 **Result flags** `isFetchedAfterMount` and `isEnabled`.
- W2-12 **`placeholderData` function** receives `(previousData, previousQuery)`.
- W2-13 **`structuralSharing`** (default true): when new data equals the old data, the old instance is
  kept (no emission, B04). `false` keeps the new instance; a function `(old, new) -> data` merges.
- W2-14 **`queryHash`** is exposed on a query; `queryKeyHashFn` option overrides how keys are hashed
  (queries with the same hash are the same entry).
- W2-15 **Durations are validated:** a negative `staleTime`, `gcTime`, `refetchInterval` or retry delay
  is rejected at the call (Kotlin `IllegalArgumentException`, Swift `preconditionFailure`).
- W2-16 **`refetchIntervalInBackground`** (default false): true keeps polling while unfocused (D06 otherwise).

## 13. Wave 3: cache API (TanStack parity)

Same rules as §12: names match on both platforms, each item has a `W3_xx` test, every TanStack row that
needed it is ported.

- W3-01 **Public `QueryCache`** (`client.queryCache`): `find(filters)` (first exact-or-matching query),
  `findAll(filters)`, `getAll()`, `build(options)` (get or create), `remove(query)`, `clear()`.
- W3-02 **Query cache events.** `queryCache.subscribe(listener)` returns an unsubscribe handle. Events:
  `added`, `removed`, `updated(action)`, `observerAdded`, `observerRemoved`, `observerResultsUpdated`,
  `observerOptionsUpdated`; each carries the query.
- W3-03 **Query cache callbacks** given at client creation: `onSuccess(data, query)`, `onError(error, query)`,
  `onSettled(data, error, query)`; they run once per fetch outcome, before observers are notified.
- W3-04 **Public `MutationCache`** (`client.mutationCache`): `find`, `findAll`, `getAll`, `build`, `remove`,
  `clear`, `subscribe(listener)` with events `added`, `removed`, `updated(action)`, `observerAdded`,
  `observerRemoved`, `observerOptionsUpdated`.
- W3-05 **Mutation cache callbacks** `onMutate(variables, mutation)`, `onSuccess`, `onError`, `onSettled`
  (each also gets the mutation). They are awaited and run before the matching option hook.
- W3-06 **Mutation `gcTime`** (default 5 min). A finished mutation stays in the mutation cache until
  `gcTime` after its last observer leaves; the timer also starts when the mutation is built and when it
  settles; a pending mutation is never removed. `isMutating` counts pending
  mutations only. `mutationState(filters, select)` returns and `watchMutationState` observes the states
  of matching mutations (TanStack `useMutationState`).
- W3-07 **`getQueriesData(filters)`** returns `[(key, data)]` of matching queries;
  **`setQueriesData(filters, updater)`** updates each matching query and returns the pairs. Neither creates queries.
- W3-08 **Defaults getters:** `getQueryDefaults(key)`, `getMutationDefaults(key)` (merged over every
  matching registration, D18 matching), `defaultQueryOptions(options)` (client + key defaults + options).
- W3-09 **`cancelQueries(filters, revert = true)`:** `revert = false` keeps the state as it is at cancel
  time; the query ends `idle`. (D30: no `CancelledError` left in the state either way.)
- W3-10 **Infinite imperative calls:** `fetchInfiniteQuery`, `prefetchInfiniteQuery`,
  `ensureInfiniteQueryData`, with `pages = N` (load up to N pages with `getNextPageParam`, stop early
  when it returns null/nil). `ensureQueryData` / `ensureInfiniteQueryData` take `revalidateIfStale`:
  return cached data now and refetch stale data in the background.
- W3-11 **Manager event sources.** `focusManager` / `onlineManager` get `setEventListener(setup)`:
  `setup(setValue)` runs at once (TanStack) and again on the next subscribe after a cleanup; it returns a
  cleanup that runs when the last listener leaves; replacing the setup runs the previous cleanup. A shared `Subscribable` base exposes
  `hasListeners`, `onSubscribe`, `onUnsubscribe`.
- W3-12 **Notification batching.** `notifyManager.batch { }` delivers every notification raised inside
  the block once, after it (also when the block throws); `batchCalls(fn)` wraps a callback; the scheduler
  and the notify function are replaceable (tests, main-thread delivery).
- W3-13 **Optimistic results:** `observer.getOptimisticResult(options)` computes the result for new options
  without subscribing (first frame of a screen); `observer.fetchOptimistic(options)` fetches and returns it.
- W3-15 **`find` defaults to an exact key match**, `findAll` to a partial one (`exact` is optional in filters).
  `notifyManager` belongs to the client (injectable); its default scheduler runs at once.
- W3-14 **`notifyOnChangeProps`**: a list of result property names, `all`, or a function returning one.
  The observer notifies only when one of those properties changed. Swift: applies to listeners and
  `watch` streams; SwiftUI already redraws only for properties a view reads (Observation).

## 14. Wave 4: many queries (`useQueries`)

- W4-01 **`QueriesObserver(client, queries, combine?)`**: one observer over a list of query options.
  Its result is the list of `QueryResult`s in the given order. `setQueries(list)` adds, removes and
  reorders; observers of removed entries unsubscribe; equal keys in one list share one query.
- W4-02 **`combine(results) -> R`** derives one value from the list. It re-runs only when a result or the
  combine function changed; otherwise the same value is returned (memoised).
- W4-03 **Observation:** `client.watchQueries(queries, combine)` (Kotlin `Flow`, Swift `QueryStream`).
  Adapters: Compose `rememberQueries(...)`, SwiftUI `@Queries(...)`.
- W4-04 Each entry keeps every single-query rule (mount, staleness, placeholder, select, notifyOnChangeProps).

## 15. Wave 5: persistence

- W5-01 **`dehydrate(client, options)`** returns a `DehydratedState` with queries (key, hash, state, meta,
  and whether it is an infinite query) and mutations (key, state, meta, scope). Defaults: only
  `success` queries and only paused mutations. Options: `shouldDehydrateQuery(query)`,
  `shouldDehydrateMutation(mutation)`, `serializeData(data)`.
- W5-02 **`hydrate(client, state, options)`** puts the queries and mutations into the cache. An existing
  query keeps its data when it is newer (`dataUpdatedAt`). Hydrated queries are `idle` (a running fetch is
  not restored). Options: `defaultOptions` (queries, mutations), `deserializeData(data)`.
  An infinite query stays infinite, so a refetch reloads all its pages.
- W5-03 **Hydrated paused mutations** run with `resumePausedMutations()`, using the mutation function from
  `setMutationDefaults` for their key.
- W5-04 **`persister` option:** wraps the query function (to read from or write to storage); when set,
  `networkMode` defaults to `offlineFirst`.
- W5-05 **`isRestoring`:** while the client restores a persisted cache, observers do not fetch; they fetch
  by the normal rules when restoring ends.
- W5-06 **Persist client:** `persistQueryClient(client, persister, maxAge = 24 h, buster = "")` restores
  on start (discarding a snapshot older than `maxAge` or with another `buster`), then saves after cache
  changes (throttled, 1 s). `Persister` is an interface: `persist(snapshot)`, `restore()`, `remove()`.
  Built in: an in-memory persister and a file persister. Data is turned to and from text by a
  `DehydratedStateCodec` the app gives (the library does not know the app's data types).
- W5-07 **N/A on native:** promises of pending queries (`initialPromise`, streaming dehydrate of pending
  queries, error redaction of those promises).

## 16. Wave 6: streamed queries

- W6-01 **`streamedQuery(streamFn, refetchMode = reset, reducer?, initialValue?)`** builds a query function
  from a stream (Kotlin `Flow`, Swift `AsyncSequence`). The data is written after every chunk; the query
  stays `fetching` until the stream ends; an error in the stream is the query error.
- W6-02 **Default data:** a list of chunks. With `reducer(acc, chunk)` and `initialValue`, the data is the
  reduced value.
- W6-03 **`refetchMode`:** `reset` clears data and starts as pending; `append` keeps data and adds new
  chunks; `replace` keeps showing old data and swaps it for the new result when the stream ends.
- W6-04 **Cancel** stops collecting the stream; the data collected so far stays. With
  `cancelOnUnsubscribe` (D20) leaving the screen stops the stream.

## 17. Wave 7: core fixes found by the adapter tests (backlog, not built yet)

- W7-01 **Optional fetch on option change** (TanStack `shouldFetchOptionally`): when an observer's key
  changes or `enabled` turns on, it fetches if the (new) query is stale, ignoring `refetchOnMount` and
  `retryOnMount` (these apply only to mounting). Replaces the "mount rule" wording of B22 for key changes.
- W7-02 **Optimistic result predicts that fetch:** `getOptimisticResult` shows `fetching` (and resets
  `failureCount`/`failureReason`) when subscribing or the option change will fetch, so no frame shows
  `idle` before the request starts. `getOptimisticResult(options, select)` applies a new select at once.
- W7-03 **Per-call hooks on `mutateAsync`** (`onSuccess`, `onError`, `onSettled`), same order rules as D05.
- W7-04 **Infinite query options:** `select` (observer-level, lifting D16), `initialData`, `placeholderData`,
  `fetchNextPage(cancelRefetch)` / `fetchPreviousPage(cancelRefetch)` (default true: cancels a running
  fetch, as TanStack), result flags `isRefetchError`, `isLoadingError` (also on plain queries),
  `isFetchNextPageError`/`isFetchPreviousPageError`; `isRefetching` excludes page fetches.
- W7-05 **`subscribed` option** (default true): false = the observer reads the cache but does not
  subscribe (no fetch, no refetch triggers).
- W7-06 **`retryOnMount` as a function** of the query. `setQueryData(key, updatedAt = ...)`.
  `errorUpdateCount` on `QueryResult`.
- W7-07 **Stable combine/select:** the `QueriesObserver` combine memo is keyed on the results, the combine
  function identity and the entry hashes; it does not combine at construction; a select or combine that
  throws again keeps the previous error (no endless update loop).
- W7-08 **Resolved options cache:** an observer resolves its options once per new options value (the key
  hash function runs once, not on every read).
- W7-09 **Swift Observation:** observers expose a result whose reads can be limited by
  `notifyOnChangeProps` (SwiftUI redraws only for listed props); `InfiniteQueryObserver.options` is not
  observed. A synchronous `client.startPrefetchQuery` starts a prefetch at once on every OS version.
- W7-10 **Adapter pieces:** a hydration boundary (Compose `HydrationBoundary(state) { }`, SwiftUI
  `.hydrationBoundary(state)`) that hydrates new queries at once and newer data after first render; an
  error-reset boundary (Compose `QueryErrorResetBoundary`, SwiftUI `.queryErrorResetBoundary`) that lets
  queries with errors refetch on reset; an explicit `client` parameter on every SwiftUI wrapper.
- W7-11 **`createQueryPersister`** (fine-grained persister): stores each query separately in a storage the
  app gives (`getItem`, `setItem`, `removeItem`), restores it before the query function runs.

### 17.1 API parity between Kotlin and Swift (backlog, found writing docs/)

Same concept, different shape. Each item: pick one shape (usually the one closer to TanStack), change the other
platform, note it in CHANGELOG.

- P-01 `RefetchMode` (Kotlin) vs `RefetchTrigger` (Swift): one name.
- P-02 Kotlin `option` + `optionFn` pairs vs Swift `QueryOptionValue`: one value-or-function type on Kotlin too.
- P-03 `JsonDehydratedStateCodec` vs `JSONDehydratedStateCodec`: one name; Swift drops unregistered queries silently, Kotlin has no registry.
- P-04 `streamedQuery` parameter order differs.
- P-05 `setMutationDefaults` takes `MutationOptions` (Kotlin) vs `MutationDefaults` (Swift).
- P-06 `QueryPersister` gets `(queryFn, context, query)` on Kotlin, `(queryFn, context)` on Swift.
- P-07 `cancelQueries` is plain on Kotlin, `async` on Swift.
- P-08 `throwOnError` parameter (Kotlin) vs `throws` overloads (Swift) on invalidate/refetch/reset.
- P-09 `persistQueryClientRestore`: Swift swallows read errors, Kotlin rethrows; Swift persisters throw, Kotlin's don't.
- P-10 Key shorthands: Swift has them on five bulk methods and `setQueryData(key, value)`; Kotlin on two.
- P-11 `fetchInfiniteQuery(pages:)` argument (Swift) vs `InfiniteQueryOptions.pages` (Kotlin).
- P-12 Swift `InfiniteQueryOptions` lacks `throwOnError`, `structuralSharing`, `queryKeyHashFn`.
- P-13 Compose `rememberQueries` returns `QueryResult<Any?>`; SwiftUI `@Queries` is typed.
- P-14 Kotlin has no public test clock (Swift has `ManualQueryClock`): publish one.
- P-15 SwiftUI `@Query`/`@Mutation` may clash with SwiftData's `@Query` in one file: check, document the module-qualified form.
- P-16 SwiftUI `@Query` built in `init` needs the full wrapper type (`@Query<Raw, Data>`): consider an init that infers it.

## 18. Out of scope

React-only features with no native meaning: Suspense, server rendering and streaming of pending
promises, transitions, StrictMode, React `Activity`. Devtools. Partial structural sharing of object
graphs on Swift (value types make it moot).

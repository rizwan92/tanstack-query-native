# Differences from TanStack Query

This library rebuilds the TanStack Query model natively. Most behaviour is the same, and we check it
against TanStack's own `query-core` tests (see [conformance/](../conformance/README.md)). This page lists
what is different. Numbers like D30 are in [SPEC.md](../SPEC.md).

## Names

| TanStack | Here (Kotlin / Swift) |
|---|---|
| `useQuery` | `rememberQuery` / `@Query` |
| `useInfiniteQuery` | `rememberInfiniteQuery` / `@InfiniteQuery` |
| `useMutation` | `rememberMutation` / `@Mutation` |
| `useQueries` | `rememberQueries` / `@Queries` |
| `useIsFetching`, `useIsMutating` | `rememberIsFetching`, `rememberIsMutating` / `@IsFetching`, `@IsMutating` |
| `useMutationState` | `rememberMutationState` / `@MutationStates` |
| `usePrefetchQuery` | `PrefetchQuery` / `.prefetchQuery(_:)` |
| `useIsRestoring` | `rememberIsRestoring` / `client.isRestoring` |
| `QueryClientProvider` | `QueryClientProvider` / `.queryClient(_:)` |
| `refetchOnWindowFocus` | `refetchOnFocus` |
| `refetchOnMount: true / "always" / false` | `IfStale / Always / Never` (Swift: `.ifStale / .always / .never`) |
| `retry: true` | `RetryPolicy.Always` / `.always` |
| `staleTime: Infinity`, `"static"` | `StaleTime.Infinite`, `StaleTime.Static` / `.infinite`, `.static` |
| `placeholderData: keepPreviousData` | `placeholderData = { previous, _ -> previous }` / `.keepPreviousData` |
| `queryFn: skipToken` | `queryFn = skipToken` / `queryFn: .skip` |

Durations are `kotlin.time.Duration` on Kotlin (`30.seconds`) and `QueryDuration` on Swift (`.seconds(30)`), not plain milliseconds.

## Not on native

These have no native meaning (SPEC §18, W5-07). They will not be built.

- Suspense and `useSuspenseQuery`, error boundaries as React components, transitions, StrictMode, React `Activity`.
- Server rendering and streaming of pending promises (`initialPromise`, redacted promise errors).
- Devtools.
- Partial structural sharing of object graphs on Swift. Value types make it unnecessary.

## Kept differences

TanStack's behaviour wins unless there is a native reason. These are the places where we chose another behaviour.

- **Null is never data.** Kotlin data is `T : Any`. Swift uses optionals. `setQueryData` returning null/nil leaves the query unchanged.
- **Time comes from `QueryClock`,** not a timeout provider. Tests inject a manual clock.
- **`mount()` and `unmount()` are idempotent,** not counted. The client starts listening to focus and network when it is created (D08).
- **A plain cancel never leaves a `CancelledError` in the state.** The query returns to its previous state, or stays as it is with `revert = false`, and ends `idle` (D14, D30).
- **Leaving a screen stops retries.** The running attempt finishes and is cached, but no new retry starts (D20).
  `cancelOnUnsubscribe = true` cancels the running attempt too.
- **Per-call `mutate` hooks run even with no subscriber,** because fire and forget is the normal native use (D30).
  The Compose and SwiftUI mutation helpers still reset the observer when the screen goes away, so per-call hooks stop then.
  A per-call hook that throws is ignored. It never crashes the app (D05).
- **A throwing `onError` or `onSettled` hook keeps the original mutation error.** The hook's error goes to the client's `errorHandler` (D21).
- **An observer whose query was removed and collected** attaches to the entry now in the cache and applies the mount rule (D34).
- **Restored mutations get their function from `setMutationDefaults`,** matched by mutation key (W5-03). A mutation function cannot be saved to disk.
- **The cache needs a codec to be saved.** The library does not know your data types, so you give a `DehydratedStateCodec` (see [persistence.md](persistence.md)).
- **Adapter lifetime.** Compose watches while the lifecycle is `STARTED`. SwiftUI watches while the view exists.

Same as TanStack, and worth knowing: `retry` is 3 for queries and 0 for mutations. `fetchQuery`, `prefetchQuery` and `ensureQueryData` do not retry.
`staleTime` is 0. `gcTime` is 5 minutes.

## Not yet

SPEC §17 lists work that is planned and not built. Do not rely on these.

- **Fetch on option change** (`shouldFetchOptionally`). Today a new key applies the mount rule, so `refetchOnMount = Never` also blocks the fetch for a new key.
  `getOptimisticResult` should also predict that fetch, so no frame shows `idle` before the request starts (W7-02).
- **`mutateAsync` per-call hooks.** `mutate` has `onSuccess`, `onError`, `onSettled`. `mutateAsync` has none.
- **Infinite query options:** observer `select`, `initialData`, `fetchNextPage(cancelRefetch)`.
  Result flags `isRefetchError` and `isLoadingError` (also on plain queries). Swift infinite options also lack
  `throwOnError`, `structuralSharing` and `queryKeyHashFn`.
- **The `subscribed` option** (read the cache without subscribing).
- **`retryOnMount` as a function,** `errorUpdateCount` on `QueryResult`, and `setQueryData(updatedAt)` on Swift.
- **More stable `combine` and `select`** in `QueriesObserver`: a `select` or `combine` that throws again should keep the previous error (W7-07).
- **Option resolution cache:** an observer resolves its options once per new value.
- **Swift Observation limits:** a result whose reads are limited by `notifyOnChangeProps`, and a synchronous
  `client.startPrefetchQuery` on every OS version. Today the `.prefetchQuery` view modifier starts at once only on iOS 26 and newer.
- **`HydrationBoundary`** for Compose and SwiftUI.
- **`QueryErrorResetBoundary`** for Compose and SwiftUI, and an explicit `client` parameter on every SwiftUI wrapper.
- **`createQueryPersister`:** a persister that stores each query separately.

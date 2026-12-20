# Conformance of the SwiftUI adapter with react-query

Every runtime test in TanStack Query's `react-query` package (commit `40991b1`, 23 files, 435 rows; an `it.each`
counts as one row) is checked against `QueryNativeSwiftUI`. One table per TanStack file is in this folder.

| Class | Meaning | Rows |
|---|---|---|
| ADAPTER | Behaviour of a property wrapper in a view; ported as `test_RQ_<file>_<row>_<name>`. | 147 |
| CORE | Covered by a core test (named in Ref). | 105 |
| N/A | React only: Suspense, error boundaries, SSR, transitions, StrictMode, `Activity`, TS types. | 118 |
| MISSING | Needs an API we lack (named in Ref). | 65 |

The ported tests are in `swift/Tests/QueryNativeSwiftUITests/ReactQuery/`. They host real views
(`NSHostingView` / `UIHostingController`) and use `ManualQueryClock`; the harness is in
`swift/Tests/QueryNativeSwiftUITests/TestSupport.swift` and `HostSupport.swift`.

## Adapter APIs added for these tests

- `@IsFetching(filters)` and `@IsMutating(filters)`: counts; the view redraws only when the count changes, and a burst of
  cache events is read once.
- `@MutationStates(filters, select:)`: TanStack `useMutationState`. Named with an `s` because `QueryNative.MutationState`
  is the state of one mutation and the two names would clash in files that import both modules.
- `.prefetchQuery(options)` and `.prefetchInfiniteQuery(options, pages:)`: TanStack `usePrefetchQuery` /
  `usePrefetchInfiniteQuery`.
- Restore-aware behaviour was already in core (`QueryObserver` waits while `client.isRestoring`); tests cover it.

## Open gaps (MISSING rows, by count)

- Core: per-call `onSuccess`/`onError`/`onSettled` on `mutateAsync` (10).
- `HydrationBoundary` (10, two of them also need pending-query dehydration) and `QueryErrorResetBoundary` (7).
- Explicit `client:` parameter on the wrappers (7).
- Core: untracked `QueryObserver.result` reads, so `notifyOnChangeProps` can limit SwiftUI redraws (4).
- Core: `subscribed` option (5).
- `select` on `@InfiniteQuery` (4); stable `select` identity on `@Query` (2); stable `combine` on `@Queries` (3).
- `createQueryPersister` storage helper (3).
- Core: `isRefetchError`/`isLoadingError` (3), `fetchNextPage(cancelRefetch:)` (2), infinite `isRefetching` (1),
  `retryOnMount` as a function (2), the TanStack key/enabled-change fetch rule `shouldFetchOptionally` (2),
  `setQueryData(updatedAt:)` (1).

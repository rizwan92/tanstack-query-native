# Conformance with TanStack Query

We check every runtime test in TanStack Query's `query-core` (commit `40991b1`, 22 files, 663 rows;
an `it.each` counts as one row) against this library. One table per TanStack file is in
[`tanstack/`](tanstack/). Each row is classified:

| Class | Meaning | Rows |
|---|---|---|
| COVERED | One of our tests already checks it. | 93 |
| PORT | We have the feature; the test must be written on both platforms. | 131 |
| FEATURE | Needs a feature we do not have yet. | 292 |
| DIFFERS | We chose another behaviour. Each case is settled in SPEC §10 (D18–D31). | 30 |
| N/A | No meaning on native: SSR/`isServer`, JS promises/thenables, `AbortSignal` getters, TS types, JS-only helpers. | 117 |

**Goal:** every row except N/A ends up COVERED on both Kotlin and Swift. A ported test is named
`TQ_<file>_<row>_<shortName>` (Kotlin `fun TQ_queryObserver_54_disabledHasNoTimers()`,
Swift `func test_TQ_queryObserver_54_disabledHasNoTimers()`), and its row's class becomes COVERED with that name.

## Missing features, by wave

Counts are TanStack tests that need the feature (a test can need two).

**Wave 1: behaviour alignment and ports (no new features). Done:** 153 rows ported on Kotlin, 152 on Swift.
The others are skipped as kept differences (D30) or as impossible in one language; see
[`ported-kotlin.md`](ported-kotlin.md) and [`ported-swift.md`](ported-swift.md). Kotlin has 222 tests and Swift 227.
- The DIFFERS decisions D18–D31.
- All 131 PORT rows.

**Wave 2: query and mutation options. Done:** Kotlin 339 tests, Swift 341; ported rows listed in the `ported-*.md` files.
- `staleTime: static`, and `staleTime` as a function (18).
- `skipToken` (9).
- Using functions for these options: `enabled`, `refetchOnMount`/`refetchOnFocus`/`refetchOnReconnect`, `refetchInterval`, `initialData`, `initialDataUpdatedAt` (15).
- `select` error handling and memoisation, plus `select` on `fetchQuery` and on infinite queries (16).
- `throwOnError` (10).
- `meta` on queries and mutations, plus `client`, `meta` and `mutationKey` in the function contexts (13).
- `networkMode: offlineFirst` (4).
- Retries that pause while the app is unfocused (3).
- `retry: true` (infinite retries).
- `retryOnMount` (1).
- These result flags: `isFetchedAfterMount`, `isEnabled` (2).
- `placeholderData` given the previous query (1).
- `structuralSharing`, keeping equal data's old instance (15).
- `queryHash` and `queryKeyHashFn` (3).
- Rejecting negative durations (1).

**Wave 3: cache API. Done:** Kotlin 455 tests, Swift 450.
- Public `QueryCache`/`MutationCache` with `find`, `findAll`, `getAll`, `remove` and `clear` (6).
- Cache event subscriptions (14).
- Global `onSuccess`/`onError`/`onSettled`/`onMutate` callbacks on both caches (12).
- `getQueriesData`/`setQueriesData` (6).
- `getQueryDefaults`/`getMutationDefaults`/`defaultQueryOptions` (5).
- `cancelQueries(revert = false)` (1).
- Mutation `gcTime` and keeping finished mutations (12).
- `fetchInfiniteQuery`/`prefetchInfiniteQuery`/`ensureInfiniteQueryData`, `pages: N` and `revalidateIfStale` (11).
- Manager event sources with first-subscriber and last-subscriber hooks (15).
- Notification batching through a `notifyManager` (6).
- `getOptimisticResult`/`fetchOptimistic` for the first frame (7).
- `notifyOnChangeProps` and tracked props (6). On Swift, Observation already tracks which properties a view reads.

**Wave 4: many queries at once.** `QueriesObserver` with `combine`, the engine behind `useQueries` (40).

**Wave 5: persistence**
- `dehydrate`/`hydrate` for queries, infinite queries and paused mutations, with `serializeData` (45).
- A `persister` option (6).
- `isRestoring` (1).
- Storage persisters: a file or DataStore store on Android, a file store on iOS. These follow TanStack's `query-persist-client-*` packages.

**Wave 6: streamed queries.** `streamedQuery` from a Kotlin `Flow` / Swift `AsyncSequence`, with `refetchMode` and `reducer` (21).

**After the core:** port the matching TanStack adapter tests to `query-compose` and `QueryNativeSwiftUI`.
Those adapter tests come from `react-query`'s `useQuery`, `useInfiniteQuery`, `useMutation`, `useQueries`,
`useIsFetching` and `useMutationState`, with React-only cases such as Suspense and error boundaries
marked N/A. Devtools are out of scope. Compose: done, see [`react-query/`](react-query/).

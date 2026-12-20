# Conformance with TanStack `react-query` hook tests (Compose)

Every runtime test in TanStack's `react-query` package (commit `40991b1`, 23 files, 433 rows; an `it.each` or a
`describe.each` counts as one row) is classified against the Compose adapter (`kotlin/query-compose`). One table per
TanStack file is in this folder. The SwiftUI classification is in [`../react-query-swiftui/`](../react-query-swiftui/).

| Class | Meaning | Rows |
|---|---|---|
| ADAPTER | Hook, lifecycle or recomposition behaviour the adapter must show; ported as a Compose UI test. | 151 |
| CORE | A core rule already covered by a core test (named in Ref). | 118 |
| N/A | React only: Suspense, error boundaries, SSR, transitions, StrictMode, React `Activity`, TS types. | 118 |
| MISSING | Needs an API we do not have (named in Ref). | 46 |

Ported tests are named `RQ_<file>_<row>_<shortName>` and live in
`kotlin/query-compose/src/test/kotlin/querynative/compose/Rq*Test*.kt` (Robolectric + `createComposeRule`, virtual
time from `TestEnv`). The row list is [`ported-compose.md`](ported-compose.md): 150 of 151 ADAPTER rows are
ported (useInfiniteQuery #3 needs `placeholderData` on infinite queries); 13 tests are ignored, each naming the core
change it waits for.

Adapter APIs added for these rows: `rememberIsFetching`, `rememberIsMutating`, `rememberMutationState`,
`PrefetchQuery`, `PrefetchInfiniteQuery`, `rememberIsRestoring`.

**Still MISSING (46 rows):** `HydrationBoundary` (8, plus 2 that also need pending-query dehydration), `QueryErrorResetBoundary` (7), per-call hooks on `mutateAsync`
(10, core), `select` on infinite queries (4), `isRefetchError` (3), `fetchNextPage(cancelRefetch)` (2), the
`subscribed` option (5), the `createQueryPersister` storage helper (3) and the function form of `retryOnMount` (2, core).

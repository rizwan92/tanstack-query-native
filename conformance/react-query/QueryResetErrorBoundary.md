# QueryResetErrorBoundary.test.tsx

Source: `QueryResetErrorBoundary.test.tsx` @ TanStack Query commit `40991b1`. Total 14 tests: ADAPTER 0, CORE 1, N/A 6, MISSING 7.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | QueryErrorResetBoundary › useQuery › should retry fetch if the reset error boundary has been reset | MISSING | `QueryErrorResetBoundary` | reset must make the errored query fetch again on remount |
| 2 | QueryErrorResetBoundary › useQuery › should not throw error if query is disabled | N/A | - | rendering into a React error boundary |
| 3 | QueryErrorResetBoundary › useQuery › should not throw error if query is disabled, and refetch if query becomes enabled again | N/A | - | rendering into a React error boundary |
| 4 | QueryErrorResetBoundary › useQuery › should throw error if query is disabled and manually refetch | N/A | - | rendering into a React error boundary |
| 5 | QueryErrorResetBoundary › useQuery › should not retry fetch if the reset error boundary has not been reset | MISSING | `QueryErrorResetBoundary` | without reset, remount keeps the error and does not fetch |
| 6 | QueryErrorResetBoundary › useQuery › should retry fetch if the reset error boundary has been reset and the query contains data from a previous fetch | MISSING | `QueryErrorResetBoundary` | reset retries even when old data exists |
| 7 | QueryErrorResetBoundary › useQuery › should not retry fetch if the reset error boundary has not been reset after a previous reset | MISSING | `QueryErrorResetBoundary` | reset state is consumed once, not sticky |
| 8 | QueryErrorResetBoundary › useQuery › should throw again on error after the reset error boundary has been reset | MISSING | `QueryErrorResetBoundary` | second failure after reset surfaces the error again |
| 9 | QueryErrorResetBoundary › useQuery › should never render the component while the query is in error state | N/A | - | React boundary render ordering |
| 10 | QueryErrorResetBoundary › useQuery › should render children | N/A | - | React render smoke test |
| 11 | QueryErrorResetBoundary › useQuery › should show error boundary when using tracked queries even though we do not track the error field | CORE | TQ_queryObserver_67_throwOnErrorAlsoWatchesTheError | throwOnError watches error even when not tracked |
| 12 | QueryErrorResetBoundary › useQuery › should refetch after error when staleTime is Infinity and previous data exists (#9728) | MISSING | `QueryErrorResetBoundary` | reset must refetch even with infinite staleTime |
| 13 | QueryErrorResetBoundary › useQueries › should retry fetch if the reset error boundary has been reset | MISSING | `QueryErrorResetBoundary` | same reset rule for rememberQueries entries |
| 14 | QueryErrorResetBoundary › useQueries › should retry fetch with suspense if the reset error boundary has been reset | N/A | - | Suspense |

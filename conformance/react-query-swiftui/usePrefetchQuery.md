# usePrefetchQuery.test.tsx

Source: `usePrefetchQuery.test.tsx` @ TanStack Query commit `40991b1`. Total 6 tests: ADAPTER 4, CORE 0, N/A 2, MISSING 0.

Our API is the view modifier `.prefetchQuery(options)`. Suspense is N/A; the native part (prefetch on first render, child `@Query` joins it) is ported.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | usePrefetchQuery › should prefetch query if query state does not exist | ADAPTER | test_RQ_usePrefetchQuery_1_prefetchesWhenTheQueryDoesNotExist | starts with Task.immediate (OS 26+); child joins the prefetch |
| 2 | usePrefetchQuery › should not prefetch query if query state exists | ADAPTER | test_RQ_usePrefetchQuery_2_doesNotPrefetchWhenTheQueryExists | cached query: no prefetch; child shows cached data |
| 3 | usePrefetchQuery › should let errors fall through and not refetch failed queries | ADAPTER | test_RQ_usePrefetchQuery_3_doesNotRefetchAFailedQuery | prefetch skips an errored query; boundary part N/A |
| 4 | usePrefetchQuery › should not create an endless loop when using inside a suspense boundary | N/A | - | Suspense |
| 5 | usePrefetchQuery › should be able to recover from errors and try fetching again | N/A | - | Suspense plus QueryErrorResetBoundary / error boundary |
| 6 | usePrefetchQuery › should not create a suspense waterfall if prefetch is fired | ADAPTER | test_RQ_usePrefetchQuery_6_firesEveryPrefetchAtOnce | three prefetches all fetching after the first render |

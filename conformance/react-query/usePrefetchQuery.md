# usePrefetchQuery.test.tsx

Source: `usePrefetchQuery.test.tsx` @ TanStack Query commit `40991b1`. Total 6 tests: ADAPTER 4, CORE 0, N/A 2, MISSING 0.

Suspense is N/A on native; rows are ADAPTER where the prefetch-on-composition part ports to `rememberPrefetchQuery` plus `rememberQuery`.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | usePrefetchQuery › should prefetch query if query state does not exist | ADAPTER | B26, B02 | prefetch starts on composition; child rememberQuery joins it, one call |
| 2 | usePrefetchQuery › should not prefetch query if query state exists | ADAPTER | B26 | cached query: prefetch is a no-op; give rememberQuery a staleTime |
| 3 | usePrefetchQuery › should let errors fall through and not refetch failed queries | ADAPTER | B26 | port only: prefetch skips an existing errored query; boundary part N/A |
| 4 | usePrefetchQuery › should not create an endless loop when using inside a suspense boundary | N/A | - | Suspense |
| 5 | usePrefetchQuery › should be able to recover from errors and try fetching again | N/A | - | Suspense plus QueryErrorResetBoundary/error boundary |
| 6 | usePrefetchQuery › should not create a suspense waterfall if prefetch is fired | ADAPTER | B26 | three prefetches all fetching after first composition (parallel) |

# usePrefetchInfiniteQuery.test.tsx

Source: `usePrefetchInfiniteQuery.test.tsx` @ TanStack Query commit `40991b1`. Total 3 tests: ADAPTER 2, CORE 0, N/A 1, MISSING 0.

Suspense is N/A on native; rows are ADAPTER where the prefetch part ports to `rememberPrefetchInfiniteQuery` plus `rememberInfiniteQuery`.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | usePrefetchInfiniteQuery › should prefetch an infinite query if query state does not exist | ADAPTER | W3-10, TQ_queryClient_100_prefetchInfiniteQueryLoadsSeveralPages | prefetch with pages = 3 on composition; child shows all pages, three calls |
| 2 | usePrefetchInfiniteQuery › should not display fallback if the query cache is already populated | ADAPTER | W3-10 | cached pages shown on first frame, no fetch; needs staleTime on child |
| 3 | usePrefetchInfiniteQuery › should not create an endless loop when using inside a suspense boundary | N/A | - | Suspense |

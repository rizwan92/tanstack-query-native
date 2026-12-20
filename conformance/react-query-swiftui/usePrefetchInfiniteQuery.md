# usePrefetchInfiniteQuery.test.tsx

Source: `usePrefetchInfiniteQuery.test.tsx` @ TanStack Query commit `40991b1`. Total 3 tests: ADAPTER 2, CORE 0, N/A 1, MISSING 0.

Suspense is N/A on native: rows port to `.prefetchInfiniteQuery(_:pages:)` on a parent plus a child `@InfiniteQuery`; the child's pending state stands in for the fallback.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | usePrefetchInfiniteQuery › should prefetch an infinite query if query state does not exist | ADAPTER | test_RQ_usePrefetchInfiniteQuery_1_prefetchesWhenQueryStateDoesNotExist | pages 3 prefetched; child shows all pages; three calls |
| 2 | usePrefetchInfiniteQuery › should not display fallback if the query cache is already populated | ADAPTER | test_RQ_usePrefetchInfiniteQuery_2_showsCachedPagesWithoutLoading | first frame shows cached pages; child needs staleTime |
| 3 | usePrefetchInfiniteQuery › should not create an endless loop when using inside a suspense boundary | N/A | - | Suspense |

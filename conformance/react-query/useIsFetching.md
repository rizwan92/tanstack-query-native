# useIsFetching.test.tsx

Source: `useIsFetching.test.tsx` @ TanStack Query commit `40991b1`. Total 6 tests: ADAPTER 6, CORE 0, N/A 0, MISSING 0.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useIsFetching › should read the fetching count once for a burst of cache events | ADAPTER | W3-12 | burst of 47 setQueryData reads count once; Compose: one recomposition |
| 2 | useIsFetching › should update as queries start and stop fetching | ADAPTER | B32_isFetchingAndIsMutatingAreObservableCounts | enabled toggled in UI: count 0,1,0 |
| 3 | useIsFetching › should not update state while rendering | ADAPTER | B32_isFetchingAndIsMutatingAreObservableCounts | rendered count sequence 0,1,1,2,1,0 as second query enters |
| 4 | useIsFetching › should be able to filter | ADAPTER | B32_isFetchingAndIsMutatingAreObservableCounts | key filter never shows 2 |
| 5 | useIsFetching › should show the correct fetching state when mounted after a query | ADAPTER | W3_13 | first frame after query on same screen shows 1 |
| 6 | useIsFetching › should use provided custom queryClient | ADAPTER | - | rememberIsFetching(client = x) without provider |

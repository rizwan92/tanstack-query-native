# useIsFetching.test.tsx

Source: `useIsFetching.test.tsx` @ TanStack Query commit `40991b1`. Total 6 tests: ADAPTER 5, CORE 0, N/A 0, MISSING 1.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useIsFetching › should read the fetching count once for a burst of cache events | ADAPTER | test_RQ_useIsFetching_1_readsCountOnceForBurstOfCacheEvents | 47 setQueryData calls read the count once; an unchanged count does not redraw |
| 2 | useIsFetching › should update as queries start and stop fetching | ADAPTER | test_RQ_useIsFetching_2_updatesAsQueriesStartAndStopFetching | enabled toggled by props: 0, 1, 0 |
| 3 | useIsFetching › should not update state while rendering | ADAPTER | test_RQ_useIsFetching_3_countFollowsQueriesMountedLater | distinct rendered counts 0,1,2,1,0 (React records an extra 1 from the parent render) |
| 4 | useIsFetching › should be able to filter | ADAPTER | test_RQ_useIsFetching_4_filtersByKey | key filter never shows 2 |
| 5 | useIsFetching › should show the correct fetching state when mounted after a query | ADAPTER | test_RQ_useIsFetching_5_correctCountWhenMountedAfterQuery | first frame shows 1 when the query mounts first |
| 6 | useIsFetching › should use provided custom queryClient | MISSING | explicit `client:` parameter on `@IsFetching` | wrappers read the client only from `.queryClient` |

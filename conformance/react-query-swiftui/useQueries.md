# useQueries.test.tsx

Source: `useQueries.test.tsx` @ TanStack Query commit `40991b1`. Total 27 tests: ADAPTER 17, CORE 0, N/A 5, MISSING 5.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useQueries › should settle after fetched data reaches an inline selector (throws: %s) | ADAPTER | test_RQ_useQueries_1_settlesAfterFetchedDataReachesInlineSelector | both cases; per-entry select via QueriesEntry; no renders after settle |
| 2 | useQueries › should return the correct states | ADAPTER | test_RQ_useQueries_2_returnsTheCorrectStates | distinct rendered data: none, first, both |
| 3 | useQueries › should not optimistically show fetching when unsubscribed | MISSING | `subscribed` option on `@Queries` / `@Query` | no opt-out of subscribing in the adapter or options |
| 4 | useQueries › should track results | ADAPTER | test_RQ_useQueries_4_tracksResults | SwiftUI also redraws on fetchStatus; asserts distinct data nil, 1, 2 |
| 5 | useQueries › should throw error if in one of queries' queryFn throws and throwOnError is in use | N/A | test_TQ_queriesObserver_16_throwOnErrorFailureNotifiesThoughCombinedUnchanged | error boundary rendering; core rule covered |
| 6 | useQueries › should throw error if in one of queries' queryFn throws and throwOnError function resolves to true | N/A | test_TQ_queriesObserver_18_throwOnErrorFunctionTrueNotifies | error boundary rendering; core rule covered |
| 7 | useQueries › should throw error if in one of queries' queryFn rejects with a falsy error and throwOnError is in use | N/A | - | JS falsy rejection plus error boundary |
| 8 | useQueries › should throw error if in one of queries' queryFn throws and throwOnError is in use while the combined result does not change | N/A | test_TQ_queriesObserver_16_throwOnErrorFailureNotifiesThoughCombinedUnchanged | error boundary rendering; core rule covered |
| 9 | useQueries › should use provided custom queryClient | MISSING | explicit `client:` parameter on `@Queries` | wrappers read the client only from `.queryClient(_:)` |
| 10 | useQueries › should combine queries | ADAPTER | test_RQ_useQueries_10_combinesQueries | combined value rendered once both resolve |
| 11 | useQueries › should not return new instances when called without queries | ADAPTER | test_RQ_useQueries_11_doesNotReturnNewValuesWhenCalledWithoutQueries | empty list; unrelated re-render keeps an equal combined value |
| 12 | useQueries › should not have infinite render loops with empty queries (#6645) | ADAPTER | test_RQ_useQueries_12_noInfiniteRenderLoopWithEmptyQueries | empty list renders at most twice, then stays settled |
| 13 | useQueries › should only call combine with query results | ADAPTER | test_RQ_useQueries_13_callsCombineOnlyWithQueryResults | combine always gets exactly the two results |
| 14 | useQueries › should track property access through combine function | ADAPTER | test_RQ_useQueries_14_combineSeesEveryResultAndUnchangedRefetchKeepsValue | SwiftUI redraws on fetchStatus; unchanged refetch keeps combined value |
| 15 | useQueries › should synchronously track properties of all observer even if a property (isLoading) is only accessed on one observer (#7000) | ADAPTER | test_RQ_useQueries_15_tracksIsLoadingOfEveryObserverInCombine | combine with early-exit `contains`; view reaches Loaded |
| 16 | useQueries › should not have stale closures with combine (#6648) | ADAPTER | test_RQ_useQueries_16_noStaleClosuresWithCombine | combine capturing props sees the new value |
| 17 | useQueries › should optimize combine if it is a stable reference | MISSING | stable combine on `@Queries` (e.g. `combine: QueriesCombine`) | adapter re-runs combine every render; core has QueriesCombine memo |
| 18 | useQueries › should re-run combine if the functional reference changes | ADAPTER | test_RQ_useQueries_18_reRunsCombineWhenTheFunctionChanges | new combine closure on re-render runs again |
| 19 | useQueries › should not re-render if combine returns a stable reference | MISSING | stable combine on `@Queries`; redraw only on combined change | view redraws on every result change regardless of combined value |
| 20 | useQueries › should re-render once combine returns a different reference | ADAPTER | test_RQ_useQueries_20_rendersTheNewCombinedValueOnce | distinct combined values pending, foo; raw render count not asserted |
| 21 | useQueries › should track properties correctly with combine | ADAPTER | test_RQ_useQueries_21_tracksPropertiesCorrectlyWithCombine | setQueryData on one key updates the combined text |
| 22 | useQueries › should not re-run stable combine on unrelated re-render | MISSING | stable combine on `@Queries` (e.g. `combine: QueriesCombine`) | every render re-runs the combine closure |
| 23 | useQueries › should not cause infinite re-renders when removing last query | ADAPTER | test_RQ_useQueries_23_noInfiniteRendersWhenRemovingQueries | shrink to one query (last, then first); renders bounded |
| 24 | useQueries › should return correct results when queries count changes with stable combine reference | ADAPTER | test_RQ_useQueries_24_correctResultsWhenQueryCountChanges | every render: result count equals n |
| 25 | useQueries › should not fetch for the duration of the restoring period when isRestoring is true | ADAPTER | test_RQ_useQueries_25_noFetchWhileRestoring | client.isRestoring; idle pending; plus fetch when restore ends |
| 26 | useQueries › should not fetch queries with different durations for the duration of the restoring period when isRestoring is true | ADAPTER | test_RQ_useQueries_26_noFetchOfDifferentDurationsWhileRestoring | both stay pending/idle at 0, 11, 21 ms |
| 27 | useQueries › should not fetch the previous keys when a hidden Activity with changed keys is revealed | N/A | - | React Activity component |

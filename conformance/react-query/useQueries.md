# useQueries.test.tsx

Source: `useQueries.test.tsx` @ TanStack Query commit `40991b1`. Total 27 tests: ADAPTER 20, CORE 0, N/A 6, MISSING 1.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useQueries › should settle after fetched data reaches an inline selector (throws: %s) | ADAPTER | W2-04 | inline select per recomposition; recompositions stop after settle, both cases |
| 2 | useQueries › should return the correct states | ADAPTER | W4-01 | rendered list sequence: none, first, both |
| 3 | useQueries › should not optimistically show fetching when unsubscribed | MISSING | `subscribed` option on `rememberQueries`/`rememberQuery` | core rule exists (TQ_queryObserver_31); adapter has no opt-out |
| 4 | useQueries › should track results | ADAPTER | W3-14 | SwiftUI differs: Observation tracks reads; Compose needs notifyOnChangeProps |
| 5 | useQueries › should throw error if in one of queries' queryFn throws and throwOnError is in use | N/A | TQ_queriesObserver_16_throwOnErrorFailureNotifiesWithAnUnchangedCombinedResult | error boundary rendering; core shouldThrowError covered |
| 6 | useQueries › should throw error if in one of queries' queryFn throws and throwOnError function resolves to true | N/A | TQ_queriesObserver_18_throwOnErrorFnReturningTrueNotifies | error boundary rendering; core covered |
| 7 | useQueries › should throw error if in one of queries' queryFn rejects with a falsy error and throwOnError is in use | N/A | - | JS falsy rejection plus error boundary |
| 8 | useQueries › should throw error if in one of queries' queryFn throws and throwOnError is in use while the combined result does not change | N/A | TQ_queriesObserver_16_throwOnErrorFailureNotifiesWithAnUnchangedCombinedResult | error boundary rendering; core covered |
| 9 | useQueries › should use provided custom queryClient | ADAPTER | - | client parameter instead of LocalQueryClient |
| 10 | useQueries › should combine queries | ADAPTER | W4-02 | combined value rendered as results arrive |
| 11 | useQueries › should not return new instances when called without queries | ADAPTER | W4_02_combineIsMemoised | unrelated recomposition keeps the same combined instance |
| 12 | useQueries › should not have infinite render loops with empty queries (#6645) | ADAPTER | W4-01 | empty list composes once, no recomposition loop |
| 13 | useQueries › should only call combine with query results | ADAPTER | W4-02 | combine gets exactly the results list |
| 14 | useQueries › should track property access through combine function | ADAPTER | W4-02, TQ_queriesObserver_27_combinedResultIsCachedWhenNothingChanged | SwiftUI differs: Observation tracking; equal combined value after refetch, no recomposition |
| 15 | useQueries › should synchronously track properties of all observer even if a property (isLoading) is only accessed on one observer (#7000) | N/A | - | SwiftUI differs: Observation tracking may hit this; React proxy-tracking bug |
| 16 | useQueries › should not have stale closures with combine (#6648) | ADAPTER | TQ_queriesObserver_24_newCombineFunctionRecomputes | combine capturing state sees new state after recomposition |
| 17 | useQueries › should optimize combine if it is a stable reference | ADAPTER | W4_02_combineIsMemoised | remembered combine runs only on result change; Compose needs remember |
| 18 | useQueries › should re-run combine if the functional reference changes | ADAPTER | TQ_queriesObserver_24_newCombineFunctionRecomputes | new combine lambda on recomposition re-runs it |
| 19 | useQueries › should not re-render if combine returns a stable reference | ADAPTER | TQ_queriesObserver_27_combinedResultIsCachedWhenNothingChanged | constant combined value: one composition only |
| 20 | useQueries › should re-render once combine returns a different reference | ADAPTER | W4-02 | recomposes once when combined value changes |
| 21 | useQueries › should track properties correctly with combine | ADAPTER | W4-02, B03 | setQueryData on one key updates combined UI |
| 22 | useQueries › should not re-run stable combine on unrelated re-render | ADAPTER | W4_02_combineIsMemoised | unrelated state change does not re-run remembered combine |
| 23 | useQueries › should not cause infinite re-renders when removing last query | ADAPTER | TQ_queriesObserver_21_removedQueriesRecomputeTheCombinedResult | shrinking list to empty settles |
| 24 | useQueries › should return correct results when queries count changes with stable combine reference | ADAPTER | TQ_queriesObserver_13_addedQueriesRecomputeTheCombinedResult | list size changed by state; stable combine recomputes |
| 25 | useQueries › should not fetch for the duration of the restoring period when isRestoring is true | ADAPTER | W5_05_observersWaitWhileTheCacheIsRestored | no fetch while client restores; idle results rendered |
| 26 | useQueries › should not fetch queries with different durations for the duration of the restoring period when isRestoring is true | ADAPTER | W5_05_observersWaitWhileTheCacheIsRestored | both queries wait for restore end, then fetch |
| 27 | useQueries › should not fetch the previous keys when a hidden Activity with changed keys is revealed | N/A | - | React Activity component |

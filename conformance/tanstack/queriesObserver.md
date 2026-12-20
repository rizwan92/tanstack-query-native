# queriesObserver.test.tsx

Source: `queriesObserver.test.tsx` @ TanStack Query commit `40991b1632e48d50b43c0016fdf4253bd78bc62e`. Total 31 tests: COVERED 0, PORT 0, FEATURE 30, N/A 1, DIFFERS 0.

| # | describe › test title | Class | Ref | Note (≤15 words) |
|---|---|---|---|---|
| 1 | queriesObserver › should keep the current snapshot during an optimistic read for a different query list | FEATURE | QueriesObserver, getOptimisticResult | optimistic read for another query list keeps current snapshot |
| 2 | queriesObserver › should return an array with all query results | FEATURE | QueriesObserver | results array for all queries |
| 3 | queriesObserver › should return current queries via getQueries | FEATURE | QueriesObserver | getQueries returns current queries |
| 4 | queriesObserver › should update when a query updates | FEATURE | QueriesObserver | array result updates when one query updates |
| 5 | queriesObserver › should return current observers via getObservers | FEATURE | QueriesObserver | getObservers returns child observers |
| 6 | queriesObserver › should update when a query is removed | FEATURE | QueriesObserver | removing a query updates results |
| 7 | queriesObserver › should update when a query changed position | FEATURE | QueriesObserver | reordered queries keep results aligned |
| 8 | queriesObserver › should not update when nothing has changed | FEATURE | QueriesObserver | no emission when nothing changed (cf. B04) |
| 9 | queriesObserver › should trigger all fetches when subscribed | FEATURE | QueriesObserver | subscribe triggers every query fetch |
| 10 | queriesObserver › should not destroy the observer if there is still a subscription | FEATURE | QueriesObserver | observer survives while another subscription remains |
| 11 | queriesObserver › should handle duplicate query keys in different positions | FEATURE | QueriesObserver | duplicate keys at different positions |
| 12 | queriesObserver › should notify when results change during early return | FEATURE | QueriesObserver | notify on result change during early return |
| 13 | queriesObserver › should update combined result when queries are added with stable combine reference | FEATURE | QueriesObserver, combine | added queries recompute combined result |
| 14 | queriesObserver › should skip combine notifications while suspense queries have no data | FEATURE | QueriesObserver, combine, suspense | no combine notifications while suspense queries lack data |
| 15 | queriesObserver › should skip combine notifications after suspense is enabled without structural changes | FEATURE | QueriesObserver, combine, suspense | enabling suspense without structural change skips combine |
| 16 | queriesObserver › should notify listeners when a query with throwOnError fails without changing the combined result | FEATURE | QueriesObserver, throwOnError | throwOnError query failure notifies though combined result unchanged |
| 17 | queriesObserver › should not notify listeners when a query without throwOnError fails without changing the combined result | FEATURE | QueriesObserver, throwOnError | without throwOnError failure does not notify |
| 18 | queriesObserver › should notify listeners when a query with throwOnError function returning true fails without changing the combined result | FEATURE | QueriesObserver, throwOnError | throwOnError function returning true notifies |
| 19 | queriesObserver › should not notify listeners when a query with throwOnError function returning false fails without changing the combined result | FEATURE | QueriesObserver, throwOnError | throwOnError function returning false does not notify |
| 20 | queriesObserver › should not notify listeners while a query with throwOnError refetches after failing without changing the combined result | FEATURE | QueriesObserver, throwOnError | no notification while a failed throwOnError query refetches |
| 21 | queriesObserver › should handle queries being removed with stable combine reference | FEATURE | QueriesObserver, combine | removed queries recompute combined result |
| 22 | queriesObserver › should not return a stale combined result when a query updates before setQueries is called with the new queries | FEATURE | QueriesObserver, combine | no stale combined result when query updates before setQueries |
| 23 | queriesObserver › should update combined result when queries are replaced with different ones (same length) | FEATURE | QueriesObserver, combine | replacing queries (same length) recomputes combined |
| 24 | queriesObserver › should recalculate combined result when combine function changes | FEATURE | QueriesObserver, combine | new combine function recomputes result |
| 25 | queriesObserver › should use fallback result when combineResult is called without raw argument | FEATURE | QueriesObserver, combine | combine fallback when raw result omitted |
| 26 | queriesObserver › should return observer result directly when notifyOnChangeProps is set | FEATURE | QueriesObserver, notifyOnChangeProps | observer result returned directly when notifyOnChangeProps set |
| 27 | queriesObserver › should return cached combined result when nothing has changed | FEATURE | QueriesObserver, combine | combined result cached when nothing changed |
| 28 | queriesObserver › should cache the falsy combined result %s when nothing has changed | FEATURE | QueriesObserver, combine | falsy combined values cached; cases zero, negative zero, NaN, false, empty string, null, undefined, zero bigint |
| 29 | queriesObserver › should track properties on all observers when trackResult is called | FEATURE | QueriesObserver, trackResult/tracked props | trackResult tracks props on all child observers |
| 30 | queriesObserver › should subscribe to new observers when a query is added while subscribed | FEATURE | QueriesObserver | query added while subscribed gets subscribed |
| 31 | queriesObserver › should not keep queries it moved off alive after they are removed from the cache (#12656) | N/A | - | V8 WeakRef/gc leak check; native analog: observerCount 0 after setQueries |

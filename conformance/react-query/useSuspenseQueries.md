# useSuspenseQueries.test.tsx

Source: `useSuspenseQueries.test.tsx` @ TanStack Query commit `40991b1`. Total 27 tests: ADAPTER 0, CORE 0, N/A 27, MISSING 0.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useSuspenseQueries › should suspend on mount | N/A | - | Suspense |
| 2 | useSuspenseQueries › should resolve queries | N/A | - | Suspense |
| 3 | useSuspenseQueries › should not suspend on mount if query has been already fetched | N/A | - | Suspense |
| 4 | useSuspenseQueries › should not break suspense when queries change without resolving | N/A | - | Suspense |
| 5 | useSuspenseQueries › should suspend only once per queries change | N/A | - | Suspense |
| 6 | useSuspenseQueries › should only call combine after resolving | N/A | - | Suspense |
| 7 | useSuspenseQueries › should not call combine while reset queries are pending again | N/A | - | Suspense |
| 8 | useSuspenseQueries › should handle duplicate query keys without infinite loops | N/A | - | Suspense |
| 9 | useSuspenseQueries › should suspend all queries in parallel | N/A | - | Suspense |
| 10 | useSuspenseQueries › should not unmount before all promises fetched | N/A | - | Suspense |
| 11 | useSuspenseQueries › should suspend on offline when query changes, and data should not be undefined | N/A | - | Suspense |
| 12 | useSuspenseQueries › should throw error when a queryFn rejects with a falsy error | N/A | - | Suspense |
| 13 | useSuspenseQueries › should throw error when queryKey changes and new query fails | N/A | - | Suspense |
| 14 | useSuspenseQueries › should keep previous data when wrapped in a transition | N/A | - | Suspense |
| 15 | useSuspenseQueries › should not request old data inside transitions (issue #6486) | N/A | - | Suspense |
| 16 | useSuspenseQueries › should still suspense if queryClient has placeholderData config | N/A | - | Suspense |
| 17 | useSuspenseQueries › should show error boundary even with gcTime:0 (#7853) | N/A | - | Suspense |
| 18 | useSuspenseQueries › gc (with fake timers) › should gc when unmounted while fetching with low gcTime (#8159) | N/A | - | Suspense |
| 19 | useSuspenseQueries › should log an error when skipToken is passed as queryFn | N/A | - | Suspense |
| 20 | useSuspenseQueries › should log an error when skipToken is used in development environment | N/A | - | Suspense |
| 21 | useSuspenseQueries › should not log an error when skipToken is used in production environment | N/A | - | Suspense |
| 22 | useSuspenseQueries › should only suspend queries that are pending when the slower query already has data | N/A | - | Suspense |
| 23 | useSuspenseQueries › should only suspend queries that are pending when the faster query already has data | N/A | - | Suspense |
| 24 | useSuspenseQueries › should not suspend and not refetch when all queries have fresh cached data | N/A | - | Suspense |
| 25 | useSuspenseQueries › should not suspend and only refetch the stale query when one query has fresh and the other has stale cached data | N/A | - | Suspense |
| 26 | useSuspenseQueries › should not suspend and only refetch the stale query when one query has stale and the other has fresh cached data | N/A | - | Suspense |
| 27 | useSuspenseQueries › should not suspend but refetch when all queries have stale cached data | N/A | - | Suspense |

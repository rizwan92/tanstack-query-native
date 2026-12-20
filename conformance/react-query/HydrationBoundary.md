# HydrationBoundary.test.tsx

Source: `HydrationBoundary.test.tsx` @ TanStack Query commit `40991b1`. Total 12 tests: ADAPTER 0, CORE 1, N/A 3, MISSING 8.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | React hydration › should hydrate queries to the cache on context | MISSING | `HydrationBoundary` | core hydrate exists (W5-02); no composable that hydrates on entry |
| 2 | React hydration › should hydrate queries to the cache on custom context | MISSING | `HydrationBoundary` | Compose would take an explicit client parameter instead of custom context |
| 3 | React hydration › ReactQueryCacheProvider with hydration support › should hydrate new queries if queries change | MISSING | `HydrationBoundary` | boundary must re-hydrate when the given state changes |
| 4 | React hydration › ReactQueryCacheProvider with hydration support › should hydrate new but not existing queries if transition is aborted | N/A | - | React transitions; existing-query deferral is React-specific |
| 5 | React hydration › ReactQueryCacheProvider with hydration support › should hydrate queries to new cache if cache changes | MISSING | `HydrationBoundary` | boundary must hydrate again when the provided client changes |
| 6 | React hydration › should not hydrate queries if state is null | MISSING | `HydrationBoundary` | boundary should accept a null state and do nothing |
| 7 | React hydration › should not hydrate queries if state is undefined | MISSING | `HydrationBoundary` | same as null on native; one test covers both |
| 8 | React hydration › should not hydrate queries if state is not an object | N/A | - | type system forbids a non-object state |
| 9 | React hydration › should handle state without queries property gracefully | CORE | TQ_hydration_18_emptyOrMissingPartsAreAccepted | core hydrate accepts missing parts |
| 10 | React hydration › should not infinite loop when hydrating promises that resolve to errors | N/A | W5-07 | pending-query promises are not hydrated on native |
| 11 | React hydration › should not refetch when query has enabled set to false | MISSING | `HydrationBoundary` | hydrated query plus disabled observer must not fetch |
| 12 | React hydration › should not refetch when query has staleTime set to Infinity | MISSING | `HydrationBoundary` | hydrated fresh data plus infinite staleTime must not fetch |

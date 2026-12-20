# infiniteQueryBehavior.test.tsx

Source: `infiniteQueryBehavior.test.tsx` @ TanStack Query commit `40991b1632e48d50b43c0016fdf4253bd78bc62e`. Total 10 tests: COVERED 0, PORT 6, FEATURE 1, N/A 2, DIFFERS 1.

| # | describe › test title | Class | Ref | Note (≤15 words) |
|---|---|---|---|---|
| 1 | InfiniteQueryBehavior › should throw an error if the queryFn is not defined | N/A | - | queryFn is required by the infinite options type |
| 2 | InfiniteQueryBehavior › should apply the maxPages option to limit the number of pages | PORT | B36 | maxPages: prev/next cycles, context args, refetch only loaded pages |
| 3 | InfiniteQueryBehavior › should support query cancellation | DIFFERS | B16 | TanStack: direct cancel yields CancelledError state; ours only reverts silently |
| 4 | InfiniteQueryBehavior › should not refetch pages if the query is cancelled | PORT | B16 | cancel during infinite refetch stops further page calls; keep data |
| 5 | InfiniteQueryBehavior › should surface the abort reason when cancellation happens between refetched pages | N/A | - | JS AbortSignal.reason in behaviour internals; native analog is B16 case above |
| 6 | InfiniteQueryBehavior › should not enter an infinite loop when a page errors while retry is on #8046 | PORT | B07 | page error with retry retries only that page; refetch must not restart from page one |
| 7 | InfiniteQueryBehavior › should fetch even if initialPageParam is null | PORT | B33 | null initial page param (nullable TParam) still fetches |
| 8 | InfiniteQueryBehavior › should preserve a null first page parameter when refetching | PORT | B35 | refetch reuses stored first param, not changed initialPageParam |
| 9 | InfiniteQueryBehavior › should not fetch next page when getNextPageParam returns null | PORT | B34 | fetchNextPage when next param null is a no-op |
| 10 | InfiniteQueryBehavior › should use persister when provided | FEATURE | persister | queryFn wrapper for persistence/offline storage |

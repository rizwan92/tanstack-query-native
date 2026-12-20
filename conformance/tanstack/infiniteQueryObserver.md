# infiniteQueryObserver.test.tsx

Source: `infiniteQueryObserver.test.tsx` @ TanStack Query commit `40991b1632e48d50b43c0016fdf4253bd78bc62e`. Total 8 tests: COVERED 2, PORT 2, FEATURE 4, N/A 0, DIFFERS 0.

| # | describe › test title | Class | Ref | Note (≤15 words) |
|---|---|---|---|---|
| 1 | InfiniteQueryObserver › should be able to fetch an infinite query with selector | FEATURE | infinite select | select over InfiniteData (D16: none in v0.1) |
| 2 | InfiniteQueryObserver › should pass the meta option to the queryFn | FEATURE | meta | meta option passed to queryFn |
| 3 | InfiniteQueryObserver › should make getNextPageParam and getPreviousPageParam receive current pageParams | PORT | B34 | next/previous param functions receive current pageParams, also on refetch |
| 4 | InfiniteQueryObserver › should not invoke getNextPageParam and getPreviousPageParam on empty pages | PORT | B34 | setQueryData with empty pages never calls param functions |
| 5 | InfiniteQueryObserver › should stop refetching if undefined is returned from getNextPageParam | COVERED | B35 | refetch stops when getNextPageParam returns null; D12 differs for empty fetchNextPage |
| 6 | InfiniteQueryObserver › should stop refetching if null is returned from getNextPageParam | COVERED | B35 | null variant of the same refetch-stop test |
| 7 | InfiniteQueryObserver › should set infinite query behavior via getOptimisticResult and return the initial state | FEATURE | getOptimisticResult | initial infinite result before subscribing |
| 8 | InfiniteQueryObserver › should fetch with the supplied infinite options via fetchOptimistic after the query is recreated | FEATURE | fetchOptimistic | uses supplied infinite options after query recreated |

# useInfiniteQuery.test.tsx

Source: `useInfiniteQuery.test.tsx` @ TanStack Query commit `40991b1`. Total 28 tests: ADAPTER 9, CORE 10, N/A 0, MISSING 9.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useInfiniteQuery › should return the correct states for a successful query | ADAPTER | B33 | renders pending then success with one page; check full state sequence |
| 2 | useInfiniteQuery › should not throw when fetchNextPage returns an error | CORE | W2_05_throwOnError | fetchNextPageAsync returns an error result, never throws |
| 3 | useInfiniteQuery › should keep the previous data when placeholderData is set | ADAPTER | B20, W2_12_placeholderGetsPreviousDataAndQuery | key changed by state; previous pages shown as placeholder |
| 4 | useInfiniteQuery › should be able to select a part of the data | MISSING | `select` on `rememberInfiniteQuery`/`InfiniteQueryObserver` | infinite observer has no select today (D16) |
| 5 | useInfiniteQuery › should be able to select a new result and not cause infinite renders | MISSING | `select` on `rememberInfiniteQuery`/`InfiniteQueryObserver` | stable select runs once; two recompositions only |
| 6 | useInfiniteQuery › should be able to reverse the data | MISSING | `select` on `rememberInfiniteQuery`/`InfiniteQueryObserver` | select reverses pages and pageParams |
| 7 | useInfiniteQuery › should be able to fetch a previous page | ADAPTER | B34 | fetchPreviousPage from UI; isFetchingPreviousPage sequence |
| 8 | useInfiniteQuery › should be able to refetch when providing page params automatically | ADAPTER | B35 | next, previous, then refetch from UI reloads all pages |
| 9 | useInfiniteQuery › should return the correct states when refetch fails | MISSING | `isRefetchError` result flag | infinite error flags exist; isRefetchError does not |
| 10 | useInfiniteQuery › should return the correct states when fetchNextPage fails | MISSING | `isRefetchError` result flag | isFetchNextPageError exists; test also asserts isRefetchError |
| 11 | useInfiniteQuery › should return the correct states when fetchPreviousPage fails | MISSING | `isRefetchError` result flag | isFetchPreviousPageError exists; test also asserts isRefetchError |
| 12 | useInfiniteQuery › should silently cancel any ongoing fetch when fetching more | MISSING | `fetchNextPage(cancelRefetch = true)` | native ignores fetchNextPage during a refetch (D12) |
| 13 | useInfiniteQuery › should silently cancel an ongoing fetchNextPage request when another fetchNextPage is invoked | MISSING | `fetchNextPage(cancelRefetch = true)` | native second call is ignored (D12, B37) |
| 14 | useInfiniteQuery › should not cancel an ongoing fetchNextPage request when another fetchNextPage is invoked if `cancelRefetch: false` is used | CORE | B37_fetchNextPageWhileFetchingIsIgnored | native default already behaves like cancelRefetch false |
| 15 | useInfiniteQuery › should keep fetching first page when not loaded yet and triggering fetch more | CORE | B37_fetchNextPageWhileFetchingIsIgnored | fetchNextPage during first load is ignored (D12) |
| 16 | useInfiniteQuery › should stop fetching additional pages when the component is unmounted and AbortSignal is consumed | ADAPTER | D20, TQ_infiniteQueryBehavior_4_cancelDuringRefetchStopsFurtherPages | leaving screen mid-refetch stops pages; native needs cancelOnUnsubscribe |
| 17 | useInfiniteQuery › should be able to set new pages with the query client | CORE | B35 | refetch starts from cached first param, not new initialPageParam |
| 18 | useInfiniteQuery › should only refetch the first page when initialData is provided | ADAPTER | B19, B35 | rendered sequence with initialData, refetch, then fetchNextPage |
| 19 | useInfiniteQuery › should keep initialData visible alongside the error when a refetch fails | CORE | B06 | error after data keeps pages |
| 20 | useInfiniteQuery › should set hasNextPage to false if getNextPageParam returns undefined | CORE | TQ_infiniteQueryBehavior_9_noNextPageWhenGetNextPageParamGivesNull | null next param means no next page |
| 21 | useInfiniteQuery › should compute hasNextPage correctly using initialData | CORE | B34, B19 | hasNextPage computed from initialData pages |
| 22 | useInfiniteQuery › should compute hasNextPage correctly for falsy getFetchMore return value using initialData | CORE | B34 | 0 is a valid param; only null means none |
| 23 | useInfiniteQuery › should not use selected data when computing hasNextPage | MISSING | `select` on `rememberInfiniteQuery`/`InfiniteQueryObserver` | hasNextPage uses raw pages, not selected ones |
| 24 | useInfiniteQuery › should build fresh cursors on refetch | CORE | B35_refetchReloadsEveryPageInOrder | refetch recomputes each next param from fresh pages |
| 25 | useInfiniteQuery › should compute hasNextPage correctly for falsy getFetchMore return value on refetching | CORE | B35 | falsy-but-non-null param keeps paging on refetch |
| 26 | useInfiniteQuery › should cancel the query function when there are no more subscriptions | ADAPTER | D20, TQ_queryObserver_78_cancelOnUnsubscribeRefetchesOnResubscribe | leaving screen cancels fetch only with cancelOnUnsubscribe |
| 27 | useInfiniteQuery › should use provided custom queryClient | ADAPTER | - | client parameter instead of LocalQueryClient |
| 28 | useInfiniteQuery › should not fetch when queryFn is skipToken, and fetch once it is replaced | ADAPTER | W2_03_skipTokenWorksForInfiniteQueries | queryFn switched from skipToken by state; then fetches once |

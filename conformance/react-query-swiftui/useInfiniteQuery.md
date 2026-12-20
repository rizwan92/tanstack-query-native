# useInfiniteQuery.test.tsx

Source: `useInfiniteQuery.test.tsx` @ TanStack Query commit `40991b1`. Total 28 tests: ADAPTER 17, CORE 0, N/A 0, MISSING 11.

`InfiniteQueryOptions` has no `initialData`; rows 18, 19, 21 and 22 seed the cache with `setQueryData` instead (same pages, stale at once).

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useInfiniteQuery › should return the correct states for a successful query | ADAPTER | test_RQ_useInfiniteQuery_1_returnsCorrectStatesForSuccessfulQuery | pending then success with one page; every result field checked |
| 2 | useInfiniteQuery › should not throw when fetchNextPage returns an error | ADAPTER | test_RQ_useInfiniteQuery_2_fetchNextPageErrorDoesNotThrow | `fetchNextPage()` is non-throwing; error lands in the result |
| 3 | useInfiniteQuery › should keep the previous data when placeholderData is set | ADAPTER | test_RQ_useInfiniteQuery_3_keepsPreviousDataWithPlaceholderData | key changed by props; previous pages shown as placeholder |
| 4 | useInfiniteQuery › should be able to select a part of the data | MISSING | `select` on `@InfiniteQuery` / `InfiniteQueryObserver` | infinite observer has no select |
| 5 | useInfiniteQuery › should be able to select a new result and not cause infinite renders | MISSING | `select` on `@InfiniteQuery` / `InfiniteQueryObserver` | infinite observer has no select |
| 6 | useInfiniteQuery › should be able to reverse the data | MISSING | `select` on `@InfiniteQuery` / `InfiniteQueryObserver` | select reverses pages and pageParams |
| 7 | useInfiniteQuery › should be able to fetch a previous page | ADAPTER | test_RQ_useInfiniteQuery_7_fetchesPreviousPage | isFetchingPreviousPage sequence in the view |
| 8 | useInfiniteQuery › should be able to refetch when providing page params automatically | MISSING | core: infinite `isRefetching` must exclude next/previous page fetches | native isRefetching is true while fetching a next/previous page |
| 9 | useInfiniteQuery › should return the correct states when refetch fails | MISSING | core: `isRefetchError` / `isLoadingError` result flags | isFetchNextPageError exists; isRefetchError does not |
| 10 | useInfiniteQuery › should return the correct states when fetchNextPage fails | MISSING | core: `isRefetchError` / `isLoadingError` result flags | test also asserts isRefetchError |
| 11 | useInfiniteQuery › should return the correct states when fetchPreviousPage fails | MISSING | core: `isRefetchError` / `isLoadingError` result flags | test also asserts isRefetchError |
| 12 | useInfiniteQuery › should silently cancel any ongoing fetch when fetching more | MISSING | core: `fetchNextPage(cancelRefetch: true)` | native ignores fetchNextPage while any fetch runs (B37) |
| 13 | useInfiniteQuery › should silently cancel an ongoing fetchNextPage request when another fetchNextPage is invoked | MISSING | core: `fetchNextPage(cancelRefetch: true)` | native second call is ignored (B37) |
| 14 | useInfiniteQuery › should not cancel an ongoing fetchNextPage request when another fetchNextPage is invoked if `cancelRefetch: false` is used | ADAPTER | test_RQ_useInfiniteQuery_14_secondFetchNextPageDoesNotCancelTheFirst | native default behaves like cancelRefetch false |
| 15 | useInfiniteQuery › should keep fetching first page when not loaded yet and triggering fetch more | ADAPTER | test_RQ_useInfiniteQuery_15_keepsFetchingFirstPageWhenFetchMoreIsTriggered | fetchNextPage during first load is ignored |
| 16 | useInfiniteQuery › should stop fetching additional pages when the component is unmounted and AbortSignal is consumed | ADAPTER | test_RQ_useInfiniteQuery_16_stopsFetchingPagesWhenUnmountedMidRefetch | needs `cancelOnUnsubscribe: true`; cache keeps the seeded pages |
| 17 | useInfiniteQuery › should be able to set new pages with the query client | ADAPTER | test_RQ_useInfiniteQuery_17_setsNewPagesWithTheQueryClient | refetch starts from cached first param, not initialPageParam |
| 18 | useInfiniteQuery › should only refetch the first page when initialData is provided | ADAPTER | test_RQ_useInfiniteQuery_18_onlyRefetchesFirstPageWithInitialData | seeded via setQueryData; refetch then fetchNextPage sequence |
| 19 | useInfiniteQuery › should keep initialData visible alongside the error when a refetch fails | ADAPTER | test_RQ_useInfiniteQuery_19_keepsInitialDataAlongsideRefetchError | seeded via setQueryData; pages kept with the error |
| 20 | useInfiniteQuery › should set hasNextPage to false if getNextPageParam returns undefined | ADAPTER | test_RQ_useInfiniteQuery_20_hasNextPageFalseWhenNextParamIsNil | nil next param means no next page |
| 21 | useInfiniteQuery › should compute hasNextPage correctly using initialData | ADAPTER | test_RQ_useInfiniteQuery_21_computesHasNextPageFromInitialData | seeded via setQueryData |
| 22 | useInfiniteQuery › should compute hasNextPage correctly for falsy getFetchMore return value using initialData | ADAPTER | test_RQ_useInfiniteQuery_22_computesHasNextPageFalseFromInitialData | seeded via setQueryData |
| 23 | useInfiniteQuery › should not use selected data when computing hasNextPage | MISSING | `select` on `@InfiniteQuery` / `InfiniteQueryObserver` | hasNextPage must use raw pages |
| 24 | useInfiniteQuery › should build fresh cursors on refetch | ADAPTER | test_RQ_useInfiniteQuery_24_buildsFreshCursorsOnRefetch | refetch and invalidate rebuild cursors from fresh pages |
| 25 | useInfiniteQuery › should compute hasNextPage correctly for falsy getFetchMore return value on refetching | ADAPTER | test_RQ_useInfiniteQuery_25_computesHasNextPageForFalsyValueOnRefetch | new queryFn by props; refetch stops at nil next param |
| 26 | useInfiniteQuery › should cancel the query function when there are no more subscriptions | ADAPTER | test_RQ_useInfiniteQuery_26_cancelsQueryFunctionWithoutSubscriptions | needs `cancelOnUnsubscribe: true` |
| 27 | useInfiniteQuery › should use provided custom queryClient | MISSING | explicit `client:` parameter on `@InfiniteQuery` | only `.queryClient(_:)` environment today |
| 28 | useInfiniteQuery › should not fetch when queryFn is skipToken, and fetch once it is replaced | ADAPTER | test_RQ_useInfiniteQuery_28_skipTokenDoesNotFetchUntilReplaced | `.skip` replaced by a real queryFn via props |

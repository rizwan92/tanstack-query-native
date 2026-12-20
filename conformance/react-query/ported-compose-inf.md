# Ported to Compose (branch rq-inf)

useInfiniteQuery #1 → RQ_useInfiniteQuery_1_rendersPendingThenSuccessWithOnePage
useInfiniteQuery #3 → NOT PORTED: InfiniteQueryOptions has no placeholderData (QueryOptions has it; the infinite options and toQueryOptions() do not pass it through)
useInfiniteQuery #7 → RQ_useInfiniteQuery_7_fetchesPreviousPage
useInfiniteQuery #8 → RQ_useInfiniteQuery_8_refetchReloadsAllPagesAfterNextAndPrevious
useInfiniteQuery #16 → RQ_useInfiniteQuery_16_leavingMidRefetchStopsFurtherPages (initialData written with writeQueryData; needs cancelOnUnsubscribe = true; 1 page completes, not 2, because the cancelled delay stops)
useInfiniteQuery #18 → RQ_useInfiniteQuery_18_initialDataRefetchesFirstPageThenFetchesNext (initialData written with writeQueryData: InfiniteQueryOptions has no initialData)
useInfiniteQuery #26 → RQ_useInfiniteQuery_26_leavingCancelsQueryFunctionWithCancelOnUnsubscribe
useInfiniteQuery #27 → RQ_useInfiniteQuery_27_usesClientParameterWithoutProvider
useInfiniteQuery #28 → RQ_useInfiniteQuery_28_skipTokenThenRealFunctionFetchesOnce
usePrefetchQuery #1 → RQ_usePrefetchQuery_1_prefetchOnCompositionChildJoinsIt
usePrefetchQuery #2 → RQ_usePrefetchQuery_2_existingQueryIsNotPrefetched
usePrefetchQuery #3 → RQ_usePrefetchQuery_3_erroredQueryIsNotPrefetchedAgain
usePrefetchQuery #6 → RQ_usePrefetchQuery_6_prefetchesRunInParallel
usePrefetchInfiniteQuery #1 → RQ_usePrefetchInfiniteQuery_1_prefetchLoadsAllPagesOnComposition
usePrefetchInfiniteQuery #2 → RQ_usePrefetchInfiniteQuery_2_cachedPagesShowOnFirstFrame
QueryClientProvider #1 → RQ_QueryClientProvider_1_queriesUseProvidedClientsCache
QueryClientProvider #2 → RQ_QueryClientProvider_2_siblingProvidersKeepSeparateCaches
QueryClientProvider #3 → RQ_QueryClientProvider_3_queriesUseClientDefaultOptions (gcTime checked by effect: Query options are not public)
QueryClientProvider #4 → RQ_QueryClientProvider_4_readingClientWithoutProviderThrows

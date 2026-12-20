# Compose ports of react-query ADAPTER rows

One line per row: `<file> #<row> → <test>` in `kotlin/query-compose/src/test/kotlin/querynative/compose/Rq*Test*.kt`.
Ignored tests carry the bug they show; each is a core change still to make.

useQuery #3 → RQ_useQuery_3_correctStatesForSuccessfulQuery
useQuery #4 → RQ_useQuery_4_correctStatesForUnsuccessfulQuery
useQuery #10 → RQ_useQuery_10_picksUpQueryWhenRemountingWithGcTime0
useQuery #11 → RQ_useQuery_11_noInfiniteLoopWhenRemovingGcTime0Query
useQuery #14 → RQ_useQuery_14_selectsPartOfTheData
useQuery #17 → RQ_useQuery_17_stableThrowingSelectNotRerunOnRecomposition
useQuery #20 → RQ_useQuery_20_removesAQuery
useQuery #24 → RQ_useQuery_24_invalidateMarksStaleAndRefetches
useQuery #27 → RQ_useQuery_27_noFetchWhenSwitchingToDisabledQuery
useQuery #28 → RQ_useQuery_28_keepsPreviousDataWithPlaceholderData (ignored: core: getOptimisticResult misses shouldFetchOptionally (idle frame after key change))
useQuery #29 → RQ_useQuery_29_keepsPreviousDataWithPlaceholderDataAndSelect (ignored: core: getOptimisticResult misses shouldFetchOptionally (idle frame after key change))
useQuery #31 → RQ_useQuery_31_placeholderBetweenMultiplePendingQueriesWithSelect (ignored: core: getOptimisticResult misses shouldFetchOptionally (idle frame after key change))
useQuery #32 → RQ_useQuery_32_transitionsToErrorWithPlaceholderData (ignored: core: getOptimisticResult misses shouldFetchOptionally (idle frame after key change))
useQuery #33 → RQ_useQuery_33_initialDataOfNextQueryWinsOverPlaceholder (ignored: core: getOptimisticResult misses shouldFetchOptionally (idle frame after key change))
useQuery #34 → RQ_useQuery_34_keepsPreviousDataOnDisabledQueryWithPlaceholder
useQuery #35 → RQ_useQuery_35_keepsPreviousDataOnDisabledQueryOverManyKeyChanges
useQuery #36 → RQ_useQuery_36_firstQueryFnWinsAcrossComponents
useQuery #37 → RQ_useQuery_37_differentStaleTimesPerComponent
useQuery #38 → RQ_useQuery_38_recomposesWhenQueryBecomesStale
useQuery #39 → RQ_useQuery_39_disabledObserverRecomposesWhenOtherObserverFetches
useQuery #40 → RQ_useQuery_40_notifyOnDataWithSelectNoRecomposeWhenSelectedDataSame
useQuery #41 → RQ_useQuery_41_notifyOnDataNoRecomposeWhenDataSame
useQuery #42 → RQ_useQuery_42_notifyOnDataFunctionNoRecomposeWhenDataSame
useQuery #43 → RQ_useQuery_43_notifyFunctionWithNoTrackedPropsStopsRecomposition
useQuery #46 → RQ_useQuery_46_batchesRecompositions
useQuery #48 → RQ_useQuery_48_disabledStartsPendingIdle
useQuery #49 → RQ_useQuery_49_pendingByDefault
useQuery #64 → RQ_useQuery_64_retriesContinueAfterUnmountRemountDuringRetryWait
useQuery #65 → RQ_useQuery_65_restartsAfterCancelDuringRetryWait
useQuery #71 → RQ_useQuery_71_keepsInitialDataWhenKeyChanges
useQuery #81 → RQ_useQuery_81_resetsFailureCountOnSuccess
useQuery #82 → RQ_useQuery_82_usesPrefetchedDataForDependentQuery
useQuery #83 → RQ_useQuery_83_dependentQueryViaEnabled
useQuery #86 → RQ_useQuery_86_switchingKeysWithInitialAndPlaceholderData
useQuery #87 → RQ_useQuery_87_persistsDataWhenDisabled
useQuery #89 → RQ_useQuery_89_disabledStartsPendingIdle
useQuery #91 → RQ_useQuery_91_schedulesGcAfterLeavingComposition
useQuery #92 → RQ_useQuery_92_noMemoChurnWhenDataUnchanged
useQuery #93 → RQ_useQuery_93_updatesDataUponIntervalChanges
useQuery #98 → RQ_useQuery_98_refetchesWhenAnyInstanceBecomesEnabled
useQuery #99 → RQ_useQuery_99_usesPlaceholderWhileLoading
useQuery #100 → RQ_useQuery_100_usesPlaceholderForDisabledQueries
useQuery #103 → RQ_useQuery_103_selectRunsOnlyWhenMemoizedDependenciesChange
useQuery #104 → RQ_useQuery_104_selectAlwaysReturnsCorrectState
useQuery #106 → RQ_useQuery_106_cancelsQueryFunctionWithoutSubscribers
useQuery #108 → RQ_useQuery_108_refetchesWhenQuicklySwitchingBack
useQuery #109 → RQ_useQuery_109_resetQueriesShowsPendingThenNewData
useQuery #110 → RQ_useQuery_110_resetDisabledQueryDoesNotRefetch
useQuery #111 → RQ_useQuery_111_hashFunctionCalledOncePerRender (ignored: core: QueryObserver resolves options again on every getOptimisticResult and setOptions; it should reuse the resolved options for the same options instance)
useQuery #113 → RQ_useQuery_113_refetchesWhenEnabledAgainInErrorState
useQuery #114 → RQ_useQuery_114_refetchesOnKeyChangeFromError
useQuery #115 → RQ_useQuery_115_refetchesWhenSwitchingBetweenErroneousQueries (ignored: core: B22 applies the mount rule on a key change, so refetchOnMount=Never/retryOnMount=false keeps a cached errored query; TanStack refetches when stale)
useQuery #116 → RQ_useQuery_116_noErrorInPendingStateWhenRefetchingAfterError
useQuery #117 → RQ_useQuery_117_doesNotStartFetchingWhileOffline
useQuery #118 → RQ_useQuery_118_doesNotRefetchWhileOffline
useQuery #124 → RQ_useQuery_124_pausedInitialLoadNotFetchedAfterLeaving
useQuery #125 → RQ_useQuery_125_pausedRefetchResumesAfterLeaving
useQuery #127 → RQ_useQuery_127_uncancelledPausedRefetchResumesAfterLeaving
useQuery #135 → RQ_useQuery_135_errorOnMountForFailedQuery
useQuery #138 → RQ_useQuery_138_usesProvidedCustomClient
useQuery #139 → RQ_useQuery_139_notifiedOfWritesBetweenCreateAndSubscribe
useQuery #140 → RQ_useQuery_140_reusesDataReferenceWhenKeyChangesBack
useQuery #141 → RQ_useQuery_141_reusesDataReferenceWithPlaceholderData
useQuery #143 → RQ_useQuery_143_keepsPreviousDataWithCache (ignored: core: getOptimisticResult is optimistic only before subscribe, so a key change shows one placeholder frame with fetchStatus Idle)
useQuery #145 → RQ_useQuery_145_skipTokenThenRealQueryFnFetches
useQuery #147 → RQ_useQuery_147_optimisticResultWhenFetchingAfterError (ignored: core: the optimistic result keeps failureCount/failureReason of the last fetch; TanStack resets them to 0/null)
useQuery #157 → RQ_useQuery_157_noFetchWhileRestoring
useQuery #159 → RQ_useQuery_159_noLoopWithSelectKeepPreviousAndDisabled
useMutation #1 → RQ_useMutation_1_resetData
useMutation #2 → RQ_useMutation_2_resetError
useMutation #14 → RQ_useMutation_14_failureCountRestartsOnEachMutate
useMutation #30 → RQ_useMutation_30_offlineGoesStraightToPaused
useMutation #32 → RQ_useMutation_32_noStateAfterUnmount
useMutation #40 → RQ_useMutation_40_perCallHooksSkippedAfterUnmount
useMutation #45 → RQ_useMutation_45_customClientWithoutProvider
useMutation #46 → RQ_useMutation_46_chainMutateAsync
useMutation #47 → RQ_useMutation_47_chainMutateAsyncError
useMutation #48 → RQ_useMutation_48_perCallOnSuccessSetsMessage
useMutation #49 → RQ_useMutation_49_perCallOnErrorSetsMessage
useMutation #50 → RQ_useMutation_50_retryFromUiAfterPerCallOnError
useMutation #51 → RQ_useMutation_51_optimisticUiUpdateOnSuccess
useMutation #52 → RQ_useMutation_52_optimisticUiRollbackOnError
mutationOptions #3 → RQ_mutationOptions_3_isMutatingWithKeyedOptions
mutationOptions #4 → RQ_mutationOptions_4_isMutatingWithUnkeyedOptions
mutationOptions #5 → RQ_mutationOptions_5_isMutatingWithTwoOptions
mutationOptions #6 → RQ_mutationOptions_6_isMutatingFilteredByFirstKey
mutationOptions #11 → RQ_mutationOptions_11_mutationStateWithKeyedOptions
mutationOptions #12 → RQ_mutationOptions_12_mutationStateWithUnkeyedOptions
mutationOptions #13 → RQ_mutationOptions_13_mutationStateWithTwoOptions
mutationOptions #14 → RQ_mutationOptions_14_mutationStateFilteredByFirstKey
useMutationState #1 → RQ_useMutationState_1_returnsNumberOfFetchingMutations
useMutationState #2 → RQ_useMutationState_2_updatesWhenClientCleared
useMutationState #3 → RQ_useMutationState_3_filtersByMutationKey
useMutationState #4 → NOT PORTED: CORE row (predicate filter, covered by core tests)
useMutationState #5 → RQ_useMutationState_5_usesProvidedCustomClient
useMutationState #6 → RQ_useMutationState_6_isMutatingUpdatesWhenFiltersChange
useMutationState #7 → RQ_useMutationState_7_updatesWhenFiltersChange
useMutationState #8 → RQ_useMutationState_8_updatesWhenSelectChanges
useMutationState #9 → RQ_useMutationState_9_recomputesOnRerenderWithStableInputs
useMutationState #10 → RQ_useMutationState_10_rendersNonShareableSelectResults
useMutationState #11 → RQ_useMutationState_11_updatesDateSelectorOnStateChange
useMutationState #12 → RQ_useMutationState_12_updatesWhenOnlyMutationStateChanges
useMutationState #13 → RQ_useMutationState_13_preservesResultReferenceStableInputs, RQ_useMutationState_13_preservesResultReferenceInlineInputs
useMutationState #14 → RQ_useMutationState_14_readsFromChangedCustomClient (listener-count check replaced: old client's changes no longer reach the screen)
useMutationState #15 → RQ_useMutationState_15_removesSuccessfulMutationsOnClear
useMutationState #16 → RQ_useMutationState_16_returnsVariablesAfterMutate
useMutationState #17 → RQ_useMutationState_17_pendingVariablesStayUntilQueryDataRenders
useIsFetching #1 → RQ_useIsFetching_1_burstOfCacheEventsCausesNoExtraFrame (spy on isFetching replaced: no extra frame)
useIsFetching #2 → RQ_useIsFetching_2_updatesAsQueriesStartAndStop
useIsFetching #3 → RQ_useIsFetching_3_countSequenceAsSecondQueryEnters (consecutive duplicates removed)
useIsFetching #4 → RQ_useIsFetching_4_filtersByKey
useIsFetching #5 → RQ_useIsFetching_5_correctStateWhenMountedAfterQuery
useIsFetching #6 → RQ_useIsFetching_6_usesProvidedCustomClient
extra (useIsRestoring) → RQ_extra_isRestoring_reflectsClientRestoring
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
useQueries #1 → RQ_useQueries_1_settlesWithInlineSelector
useQueries #1 → RQ_useQueries_1_settlesWithInlineThrowingSelector (ignored: core: inline throwing select recomposes forever)
useQueries #2 → RQ_useQueries_2_returnsTheCorrectStates
useQueries #4 → RQ_useQueries_4_tracksResults
useQueries #9 → RQ_useQueries_9_usesProvidedCustomClient
useQueries #10 → RQ_useQueries_10_combinesQueries
useQueries #11 → RQ_useQueries_11_noNewInstanceWithoutQueries
useQueries #12 → RQ_useQueries_12_emptyQueriesComposeOnce
useQueries #13 → RQ_useQueries_13_combineGetsOnlyQueryResults
useQueries #14 → RQ_useQueries_14_combineTracksOnlyWhatItReads
useQueries #16 → RQ_useQueries_16_combineSeesCurrentState
useQueries #17 → RQ_useQueries_17_stableCombineRunsOnlyOnResultChange (ignored: core: combine memo thrashes, 7 calls instead of 3)
useQueries #18 → RQ_useQueries_18_newCombineReferenceReruns (ignored: core: combine memo thrashes, 7 calls instead of 3)
useQueries #19 → RQ_useQueries_19_constantCombineComposesOnce
useQueries #20 → RQ_useQueries_20_recomposesOnceWhenCombinedChanges
useQueries #21 → RQ_useQueries_21_setQueryDataUpdatesCombined
useQueries #22 → RQ_useQueries_22_stableCombineSkipsUnrelatedRecomposition (ignored: core: combine memo thrashes, 7 calls instead of 3)
useQueries #23 → RQ_useQueries_23_removingAQuerySettles
useQueries #24 → RQ_useQueries_24_countChangeWithStableCombine
useQueries #25 → RQ_useQueries_25_noFetchWhileRestoring
useQueries #26 → RQ_useQueries_26_noFetchWhileRestoringDifferentDurations

# Kotlin ports of TanStack rows (Waves 1–6)

One line per row: `<file> #<row> → <test>` (in `kotlin/query-core/src/test/kotlin/querynative/Tq<File>Test.kt`
unless a section says otherwise), `<file> #<row> → N/A: <reason>` or `<file> #<row> → SKIPPED: <reason>`.
A row listed twice (first as skipped, later when a wave ported it) points to the same test both times; the
summary at the end counts each row once.

## Wave 1

PORT and DIFFERS rows. The D18–D31 behaviours have their own tests in `SettledDetails2Test.kt`.

cacheGc #4 → TQ_cacheGc_4_onlyTheReplacementIsCollectedAfterARemovedFetchSettles
cacheGc #5 → TQ_cacheGc_5_unsubscribeAfterClearSchedulesNoTimerForTheRemovedQuery
cacheGc #6 → TQ_cacheGc_6_unsubscribeDuringRemovalCancellationLeavesNoTimer
focusManager #9 → TQ_focusManager_9_listenersRunOncePerChange
infiniteQueryBehavior #2 → TQ_infiniteQueryBehavior_2_maxPagesLimitsPagesAndRefetch
infiniteQueryBehavior #3 → SKIPPED: kept difference D30: a plain cancel reverts and never leaves a CancelledError in the state (the revert itself is TQ_infiniteQueryBehavior_4)
infiniteQueryBehavior #4 → TQ_infiniteQueryBehavior_4_cancelDuringRefetchStopsFurtherPages
infiniteQueryBehavior #6 → TQ_infiniteQueryBehavior_6_pageErrorWithRetryRetriesOnlyThatPage
infiniteQueryBehavior #7 → TQ_infiniteQueryBehavior_7_nullInitialPageParamStillFetches
infiniteQueryBehavior #8 → TQ_infiniteQueryBehavior_8_refetchKeepsANullFirstPageParam
infiniteQueryBehavior #9 → TQ_infiniteQueryBehavior_9_noNextPageWhenGetNextPageParamGivesNull
infiniteQueryObserver #3 → TQ_infiniteQueryObserver_3_paramFunctionsGetCurrentPageParams
infiniteQueryObserver #4 → TQ_infiniteQueryObserver_4_paramFunctionsAreNotCalledForEmptyPages
mutation #1 → TQ_mutation_1_nullVariablesArePassedThrough
mutation #3 → TQ_mutation_3_successStateSequence
mutation #4 → TQ_mutation_4_errorStateSequenceWithRetry
mutation #8 → SKIPPED: kept difference D30: per-call mutate hooks run even with no subscriber
mutation #9 → SKIPPED: kept difference D30: per-call mutate hooks run even with no subscriber
mutation #10 → TQ_mutation_10_runningMutationSeesUpdatedOptions
mutation #13 → TQ_mutation_13_nextScopedMutationStartsWhileUnfocused
mutation #14 → TQ_mutation_14_nextScopedMutationWaitsWhileOffline
mutation #15 → TQ_mutation_15_resumeDoesNotStartAQueuedScopedMutationEarly
mutation #16 → TQ_mutation_16_queuedMutationStaysPausedWhenItsOnMutateEndsEarly
mutation #17 → TQ_mutation_17_mutationUnpausesWhenOnlineAgainDuringOnMutate
mutation #19 → TQ_mutation_19_scopesRunInParallelSerialWithinAScope
mutation #26 → TQ_mutation_26_throwingOptionOnSuccessRunsOnError
mutation #28 → TQ_mutation_28_throwingOptionOnSettledRunsOnErrorAndOnSettledAgain
mutation #33 → TQ_mutation_33_settledMutationIsNotRunAgainOnResume
mutationCache #7 → TQ_mutationCache_7_optionOnMutateRunsSynchronously
mutationObserver #3 → TQ_mutationObserver_3_resubscribingFollowsTheInFlightMutation
mutationObserver #4 → TQ_mutationObserver_4_resubscribingSeesAMutationThatSettledMeanwhile
mutationObserver #6 → TQ_mutationObserver_6_newMutationKeyResetsTheObserver
mutationObserver #14 → SKIPPED: kept difference D05: a throwing per-call hook is ignored, not reported
mutationObserver #15 → SKIPPED: kept difference D05: a throwing per-call hook is ignored, not reported
mutationObserver #18 → TQ_mutationObserver_18_mutateInsideOnSuccessKeepsTheFirstOnSettled
mutationObserver #19 → TQ_mutationObserver_19_mutateInsideOnErrorKeepsTheFirstOnSettled
onlineManager #11 → TQ_onlineManager_11_listenersRunOncePerChange
query #1 → TQ_query_1_cancelledRetryDoesNotPauseItsReplacement
query #2 → TQ_query_2_cancelledQueryIsCollectedAfterGcTime
query #6 → TQ_query_6_cancellingAPausedQueryGivesACancellationError
query #7 → TQ_query_7_pausedInitialFetchIsCancelledWhenLastObserverLeaves
query #8 → TQ_query_8_cancelOnLastUnsubscribeGivesFetchQueryTheOldData
query #9 → TQ_query_9_queryFnGetsItsContext
query #11 → TQ_query_11_cancelOnUnsubscribeStopsAFetchStartedByFetchQuery
query #12 → TQ_query_12_queryFnCoroutineIsCancelledOnceAndNotRetried
query #13 → TQ_query_13_noRetryAfterExplicitCancel
query #14 → TQ_query_14_resetWhilePendingDoesNotError
query #16 → TQ_query_16_cancelledQueryCanBeRefetched
query #17 → TQ_query_17_cancellingAResolvedQueryHasNoEffect
query #18 → TQ_query_18_cancellingARejectedQueryHasNoEffect
query #20 → TQ_query_20_refetchKeepsThePreviousStatus
query #21 → TQ_query_21_gcTimeZeroRemovesRightAfterUnsubscribe
query #25 → TQ_query_25_observerCountTracksSubscriptions
query #31 → TQ_query_31_anExistingObserverIsNotAddedTwice
query #32 → TQ_query_32_removingAMissingObserverIsHarmless
query #33 → TQ_query_33_remainingObserversAreNotifiedWhenOneLeavesDuringAnUpdate
query #34 → TQ_query_34_invalidatingTwiceDoesNotChangeTheState
query #35 → TQ_query_35_joiningARunningFetchWritesNoExtraState
query #41 → TQ_query_41_initialDataUpdatedAtZeroIsKept
query #42 → TQ_query_42_queriesThatNeverFetchedAreCollected
query #43 → TQ_query_43_alwaysRevertsToIdleWhenCancelledOnUnsubscribe
query #54 → TQ_query_54_revertAfterANewObserverDoesNotOverrideItsFetch
query #55 → TQ_query_55_initialDataDoesNotCountAsADataUpdate
queryCache #9 → TQ_queryCache_9_filtersMatchCorrectly
queryCache #15 → TQ_queryCache_15_removingAnOldInstanceKeepsTheReplacement
queryClient #1 → TQ_queryClient_1_clientDefaultQueryFnIsUsed
queryClient #3 → TQ_queryClient_3_defaultOptionsAreReadable
queryClient #4 → TQ_queryClient_4_setQueryDefaultsDoesNotFetch
queryClient #7 → TQ_queryClient_7_defaultsForALongerKeyDoNotApplyToAShorterKey
queryClient #8 → TQ_queryClient_8_defaultsAlsoApplyToObservers
queryClient #15 → TQ_queryClient_15_keyWithANullPartCanBeWrittenTwice
queryClient #26 → TQ_queryClient_26_setQueryDataKeepsFetching
queryClient #34 → TQ_queryClient_34_getQueryDataMatchesExactly
queryClient #36 → TQ_queryClient_36_ensureReturnsFalsyCachedData
queryClient #39 → TQ_queryClient_39_ensureDoesNotFetchWithInitialData
queryClient #57 → TQ_queryClient_57_fetchWithGcTimeZeroThenRemoved
queryClient #58 → TQ_queryClient_58_fetchWithInfiniteGcTimeIsKept
queryClient #59 → TQ_queryClient_59_fetchQueryDoesNotForceFetch
queryClient #60 → TQ_queryClient_60_fetchOnlyWhenOlderThanStaleTime
queryClient #65 → TQ_queryClient_65_fetchQueryIgnoresEnabledFalse
queryClient #68 → TQ_queryClient_68_disabledFetchQueryFetchesInsteadOfReturningStaleInitialData
queryClient #76 → TQ_queryClient_76_queryWithGcTimeZeroThenRemoved
queryClient #77 → TQ_queryClient_77_queryWithInfiniteGcTimeIsKept
queryClient #78 → TQ_queryClient_78_queryDoesNotForceFetch
queryClient #79 → TQ_queryClient_79_queryOnlyFetchesWhenOlderThanStaleTime
queryClient #87 → TQ_queryClient_87_fetchInfiniteQueryReturnsAndCachesData
queryClient #89 → TQ_queryClient_89_infiniteQueryReturnsAndCachesData
queryClient #90 → TQ_queryClient_90_infiniteQueryFetchesWhenDisabled
queryClient #103 → TQ_queryClient_103_prefetchingInfiniteQueryCachesFirstPage
queryClient #108 → TQ_queryClient_108_prefetchedQueryIsCollectedAfterGcTime
queryClient #111 → TQ_queryClient_111_fetchedQueryIsCollectedAfterGcTime
queryClient #112 → TQ_queryClient_112_removeQueriesWithExact
queryClient #113 → TQ_queryClient_113_cancelRevertsAndFetchQueryGetsPreviousData
queryClient #116 → TQ_queryClient_116_noRefetchWhenAllObserversAreDisabled
queryClient #117 → TQ_queryClient_117_refetchWhenOneObserverIsEnabled
queryClient #118 → TQ_queryClient_118_refetchQueriesWithoutArgumentsRefetchesAll
queryClient #119 → TQ_queryClient_119_refetchAllFreshActiveQueries
queryClient #120 → TQ_queryClient_120_refetchAllStaleQueries
queryClient #121 → TQ_queryClient_121_refetchStaleActiveWithoutCancelling
queryClient #122 → TQ_queryClient_122_refetchQueriesWithoutArgumentsRefetchesActiveAndInactive
queryClient #123 → TQ_queryClient_123_refetchTypeAllRefetchesActiveAndInactive
queryClient #125 → TQ_queryClient_125_refetchOnlyInactiveQueries
queryClient #127 → TQ_queryClient_127_refetchReturnsAtOnceWhenPaused
queryClient #129 → TQ_queryClient_129_networkModeAlwaysRefetchesOffline
queryClient #136 → TQ_queryClient_136_disabledInactiveQueryIsNotRefetchedByInvalidateAll
queryClient #147 → TQ_queryClient_147_resetRefetchesQueriesMatchedByAStatePredicate
queryClient #148 → TQ_queryClient_148_resetRefetchesActiveQueriesOnly
queryClient #152 → TQ_queryClient_152_pausedMutationsResumeInParallel
queryClient #153 → TQ_queryClient_153_pausedMutationsOfOneScopeResumeInOrder
queryClient #154 → TQ_queryClient_154_resumeWhileOfflineWaitsForReconnect
queryClient #156 → TQ_queryClient_156_reconnectRefetchesQueriesAfterPausedMutations
queryClient #157 → SKIPPED: kept difference D08/D30: mount()/unmount() are idempotent, not reference-counted
queryObserver #3 → TQ_queryObserver_3_instantQueryFnStillGoesThroughPending
queryObserver #4 → TQ_queryObserver_4_disabledObserverReadsLatestData
queryObserver #6 → TQ_queryObserver_6_disabledQueryIsNotRefetchedByInvalidateAll
queryObserver #8 → TQ_queryObserver_8_enabledWhileUnsubscribedFetchesOnResubscribe
queryObserver #12 → TQ_queryObserver_12_resubscribeReadsLatestDataWithoutRefetch
queryObserver #13 → TQ_queryObserver_13_notifiesWhenSwitchingQuery
queryObserver #15 → TQ_queryObserver_15_refetchReturnsSelectedData
queryObserver #17 → TQ_queryObserver_17_selectRunsAgainWhenDataChanges
queryObserver #18 → TQ_queryObserver_18_selectRunsAgainWhenSelectorChanges
queryObserver #31 → TQ_queryObserver_31_noFetchWhenNotSubscribed
queryObserver #32 → TQ_queryObserver_32_observerWithoutQueryFnTracksTheCache
queryObserver #33 → TQ_queryObserver_33_setOptionsOnADisabledObserverThenExternalFetch
queryObserver #35 → TQ_queryObserver_35_leavingStopsRetries
queryObserver #44 → TQ_queryObserver_44_observerExposesItsCurrentQuery
queryObserver #46 → TQ_queryObserver_46_noIntervalRefetchWhileUnfocused
queryObserver #50 → TQ_queryObserver_50_placeholderGetsPreviousDataWithSelect
queryObserver #53 → TQ_queryObserver_53_disabledObserverIsNotStale
queryObserver #54 → TQ_queryObserver_54_disabledObserverSchedulesNoTimers
queryObserver #72 → TQ_queryObserver_72_backgroundErrorMakesDataStaleForFocusRefetch
queryObserver #77 → TQ_queryObserver_77_strictModeResubscribeDeduplicatesQueryFn
queryObserver #78 → TQ_queryObserver_78_cancelOnUnsubscribeRefetchesOnResubscribe
queryObserver #79 → TQ_queryObserver_79_placeholderKeptWhenSelectMapsItToNull
removable #1 → TQ_removable_1_defaultGcTimeIsFiveMinutes
removable #3 → TQ_removable_3_explicitSmallerGcTimeIsUsed
removable #7 → TQ_removable_7_infiniteGcTimeNeverSchedules
removable #8 → TQ_removable_8_reschedulingReplacesThePreviousTimer
removable #12 → TQ_removable_12_removalClearsTheScheduledTimer
retryer #4 → TQ_retryer_4_synchronousThrowIsRetried
retryer #5 → TQ_retryer_5_defaultBackoffIsExponentialCappedAt30Seconds
retryer #6 → SKIPPED: kept difference D30: no CancelledError object carrying revert/silent options
retryer #7 → TQ_retryer_7_cancelAfterSuccessIsIgnored
retryer #8 → TQ_retryer_8_leavingRejectsThePendingRetryWithTheError
retryer #9 → TQ_retryer_9_rejoiningResumesTheStoppedRetry
subscribable #8 → TQ_subscribable_8_sameListenerIsRegisteredOnce
timeoutManager #2 → SKIPPED: kept difference D30: time comes from QueryClock, not a timeout provider
utils #21 → TQ_utils_21_partialMatchWhenKeyIncludesFilter
utils #22 → TQ_utils_22_noPartialMatchWhenKeyDoesNotIncludeFilter
utils #24 → TQ_utils_24_shorterKeyDoesNotMatchLongerFilter
utils #25 → TQ_utils_25_nullPartDoesNotMatchNonNullFilter
utils #26 → TQ_utils_26_nestedNullDoesNotMatchNonNullFilter
utils #27 → TQ_utils_27_nonNullPartDoesNotMatchNullFilter
utils #28 → TQ_utils_28_nonNullNestedDoesNotMatchNullFilterValue
utils #30 → TQ_utils_30_listPartDoesNotMatchEmptyMapFilter
utils #56 → TQ_utils_56_mutationWithoutKeyNeverMatchesAKeyFilter
utils #60 → TQ_utils_60_appendKeepsTheLastMaxWhenAlreadyOverMax
utils #61 → TQ_utils_61_appendWithMaxZeroKeepsEverything
utils #65 → TQ_utils_65_prependKeepsTheFirstMaxWhenAlreadyOverMax
utils #66 → TQ_utils_66_prependWithMaxZeroKeepsEverything
utils #71 → TQ_utils_71_nestedMapKeyOrderDoesNotMatter

## Wave 2

FEATURE rows that needed SPEC §12 options (W2-01…W2-16). The W2 items have their own tests in `Wave2Test.kt`.

hydration #20 → TQ_hydration_20_queryMetaSurvivesARoundTrip (ported in Wave 5, `TqHydrationTest.kt`)
hydration #21 → TQ_hydration_21_mutationMetaSurvivesARoundTrip (ported in Wave 5, `TqHydrationTest.kt`)
infiniteQueryObserver #1 → SKIPPED: needs select on infinite queries (D16, not in SPEC §12)
infiniteQueryObserver #2 → TQ_infiniteQueryObserver_2_metaIsPassedToTheQueryFn (select part not ported: D16)
mutation #11 → TQ_mutation_11_retryWaitsWhileUnfocused
mutationObserver #8 → TQ_mutationObserver_8_newMetaLeavesASucceededMutationAlone (ported in Wave 3)
mutationObserver #9 → TQ_mutationObserver_9_eachMutationKeepsTheMetaItRanWith (ported in Wave 3)
mutationObserver #10 → TQ_mutationObserver_10_newMetaLeavesAFailedMutationAlone (ported in Wave 3)
mutationObserver #11 → TQ_mutationObserver_11_newMetaReachesAPendingMutation
queriesObserver #16 → TQ_queriesObserver_16_throwOnErrorFailureNotifiesWithAnUnchangedCombinedResult (ported in Wave 4)
queriesObserver #17 → TQ_queriesObserver_17_failureWithoutThrowOnErrorDoesNotNotify (ported in Wave 4)
queriesObserver #18 → TQ_queriesObserver_18_throwOnErrorFnReturningTrueNotifies (ported in Wave 4)
queriesObserver #19 → TQ_queriesObserver_19_throwOnErrorFnReturningFalseDoesNotNotify (ported in Wave 4)
queriesObserver #20 → TQ_queriesObserver_20_noNotificationWhileAFailedThrowOnErrorQueryRefetches (ported in Wave 4)
query #4 → TQ_query_4_retryContinuesAfterFocusComesBack
query #26 → TQ_query_26_metaIsStoredOnTheQuery
query #27 → TQ_query_27_metaIsReplacedByLaterOptions
query #28 → TQ_query_28_metaComesFromQueryDefaults
query #29 → TQ_query_29_metaIsInTheQueryFunctionContext
query #40 → TQ_query_40_initialDataUpdatedAtFunctionIsCalled
query #48 → TQ_query_48_throwingStructuralSharingFailsTheFetch
query #52 → TQ_query_52_initialDataFunctionIsCalledOnce
queryCache #13 → TQ_queryCache_13_queryHashIsComputedFromTheKey
queryCache #14 → TQ_queryCache_14_buildUsesAGivenQueryHash (ported in Wave 3)
queryClient #11 → TQ_queryClient_11_persisterDefaultsNetworkModeToOfflineFirst (ported in Wave 5, `TqWave5RowsTest.kt`)
queryClient #13 → TQ_queryClient_13_explicitNetworkModeWinsOverThePersisterDefault (ported in Wave 5, `TqWave5RowsTest.kt`)
queryClient #16 → TQ_queryClient_16_setQueryDataUsesTheDefaultKeyHashFunction
queryClient #24 → TQ_queryClient_24_structuralSharingFalseKeepsTheNewInstance
queryClient #25 → TQ_queryClient_25_customStructuralSharingFunction
queryClient #40 → TQ_queryClient_40_staticReturnsCachedData
queryClient #41 → SKIPPED: kept difference D30: null is never data
queryClient #42 → TQ_queryClient_42_staticWithoutDataFetchesOnce
queryClient #43 → TQ_queryClient_43_staticWithInitialDataDoesNotFetch
queryClient #44 → TQ_queryClient_44_staticCanBeRevalidatedByACallWithStaleTimeZero
queryClient #48 → TQ_queryClient_48_infiniteStaticReturnsCachedData
queryClient #49 → TQ_queryClient_49_infiniteStaticWithoutDataFetchesTheFirstPage
queryClient #56 → TQ_queryClient_56_fetchQueryReadsStaticDataEvenWhenInvalidated
queryClient #61 → TQ_queryClient_61_fetchQueryPassesNewMetaEachCall
queryClient #66 → TQ_queryClient_66_fetchQueryIgnoresAnEnabledCallback
queryClient #67 → TQ_queryClient_67_disabledFetchQueryFetchesAndAppliesSelect
queryClient #69 → TQ_queryClient_69_skipTokenWithoutCachedDataThrows
queryClient #70 → TQ_queryClient_70_skipTokenReturnsCachedStaticData
queryClient #71 → TQ_queryClient_71_skipTokenAndEnabledFalseReturnCachedData
queryClient #72 → TQ_queryClient_72_skipTokenWithNoCachedDataThrows
queryClient #73 → TQ_queryClient_73_enabledCallbackReturningFalseStillFetches
queryClient #74 → TQ_queryClient_74_enabledCallbackReturningTrueFetchesStaleData
queryClient #75 → TQ_queryClient_75_staticIsReadFromCacheEvenWhenInvalidated
queryClient #80 → TQ_queryClient_80_staleTimeFunctionIsEvaluatedOnce
queryClient #81 → TQ_queryClient_81_queryPassesNewMetaEachCall
queryClient #84 → TQ_queryClient_84_selectIsAppliedToFreshCachedData
queryClient #85 → TQ_queryClient_85_selectIsAppliedToFetchedData
queryClient #91 → TQ_queryClient_91_infiniteFetchesWhenDisabledAndAppliesSelect
queryClient #92 → TQ_queryClient_92_infiniteSkipTokenReturnsCachedData
queryClient #93 → TQ_queryClient_93_infiniteSkipTokenWithoutCachedDataThrows
queryClient #94 → TQ_queryClient_94_infiniteSkipTokenWithNoCachedDataThrows
queryClient #95 → TQ_queryClient_95_infiniteStaleTimeFunctionRefetchesWhenStale
queryClient #96 → TQ_queryClient_96_infiniteStaticIsReadFromCacheEvenWhenInvalidated
queryClient #97 → TQ_queryClient_97_selectIsAppliedToInfiniteData
queryClient #126 → TQ_queryClient_126_refetchQueriesThrowsWithThrowOnError
queryClient #128 → TQ_queryClient_128_pausedQueryWithThrowOnErrorClearedSilently
queryClient #130 → TQ_queryClient_130_refetchQueriesSkipsStaticQueries
queryClient #137 → TQ_queryClient_137_invalidateAllSkipsInactiveSkipTokenQueries
queryClient #140 → TQ_queryClient_140_invalidateRefetchesStaticQueriesWithoutData
queryClient #141 → TQ_queryClient_141_invalidateDoesNotRefetchStaticQueries
queryClient #142 → TQ_queryClient_142_resetRefetchesActiveStaticQueries
queryClient #143 → TQ_queryClient_143_resetToInitialDataDoesNotRefetchStaticQueries
queryObserver #1 → TQ_queryObserver_1_throwingSelectIsAnErrorAndSelectsAgainWhenItsInputComesBack
queryObserver #9 → TQ_queryObserver_9_enabledCallbackTurnedOnAfterUnsubscribeIsNotRefetched
queryObserver #10 → TQ_queryObserver_10_enabledCallbackTurnedOnWhileObservedIsRefetchedAsActive
queryObserver #11 → TQ_queryObserver_11_enabledCallbackValueDecidesActiveOrInactive
queryObserver #19 → TQ_queryObserver_19_selectDoesNotRunAgainWhenDataAndSelectorAreUnchanged
queryObserver #20 → TQ_queryObserver_20_selectDoesNotRunAgainWhenRefetchedDataIsEqual
queryObserver #21 → TQ_queryObserver_21_cachedSelectErrorKeepsTheResultStable
queryObserver #22 → TQ_queryObserver_22_throwingSelectorKeepsTheResultInError
queryObserver #23 → TQ_queryObserver_23_throwingSelectorOnPlaceholderIsNotPlaceholderData
queryObserver #24 → TQ_queryObserver_24_throwingSelectorKeepsTheLastSelectedData
queryObserver #25 → TQ_queryObserver_25_selectErrorDoesNotLeakIntoAnotherQuery
queryObserver #26 → TQ_queryObserver_26_selectErrorDoesNotLeakThroughThePlaceholderPath
queryObserver #27 → TQ_queryObserver_27_resetClearsTheSelectError
queryObserver #30 → TQ_queryObserver_30_disabledByCallbackDoesNotFetchOnSubscribe
queryObserver #37 → TQ_queryObserver_37_refetchesAtTheIntervalReturnedByAFunction
queryObserver #38 → TQ_queryObserver_38_refetchIntervalFunctionGetsTheQuery
queryObserver #45 → TQ_queryObserver_45_refetchWithThrowOnErrorThrows
queryObserver #49 → TQ_queryObserver_49_placeholderGetsThePreviousQueryWithSelect
queryObserver #51 → TQ_queryObserver_51_stableSelectIsNotRerunForPreviousDataPlaceholder
queryObserver #56 → TQ_queryObserver_56_staleTimeAsAFunctionOfTheQuery
queryObserver #57 → TQ_queryObserver_57_staticQueriesAreNotStale
queryObserver #61 → TQ_queryObserver_61_refetchOnFocusFunctionReturningTrueRefetchesStaleData
queryObserver #62 → TQ_queryObserver_62_refetchOnFocusFunctionReturningFalseDoesNotRefetch
queryObserver #63 → TQ_queryObserver_63_refetchOnFocusFunctionReturningAlwaysRefetchesFreshData
queryObserver #67 → TQ_queryObserver_67_throwOnErrorAlsoWatchesTheError (explicit props list, W3-14) (ported in Wave 3)
queryObserver #68 → TQ_queryObserver_68_withoutThrowOnErrorTheErrorIsNotWatched (explicit props list, W3-14) (ported in Wave 3)
queryObserver #69 → TQ_queryObserver_69_retryOnMountFalseDoesNotRefetchAnErroredQuery
queryObserver #70 → TQ_queryObserver_70_staticBlocksRefetchOnMountAlways
queryObserver #71 → TQ_queryObserver_71_staticWithBackgroundErrorIsNotRefetchedOnFocus
queryObserver #74 → TQ_queryObserver_74_isEnabledFollowsTheEnabledCallback
queryObserver #75 → TQ_queryObserver_75_isEnabledIsTrueByDefault
retryer #1 → TQ_retryer_1_cancelledRetryDoesNotPauseOfflineOrUnfocused
retryer #12 → TQ_retryer_12_offlineFirstStartsOfflineButPausesTheRetry
retryer #13 → TQ_retryer_13_networkModeDecidesWhetherAFetchCanStartOffline
retryer #14 → N/A: W5-07, `initialPromise` is a JS promise of a pending query
utils #1 → TQ_utils_1_customKeyHashFunctionIsUsed
utils #35 → TQ_utils_35_equalListKeepsThePreviousInstance
utils #36 → TQ_utils_36_longerListIsACopy
utils #37 → TQ_utils_37_shorterListIsACopy
utils #38 → TQ_utils_38_equalEmptyListKeepsThePreviousInstance
utils #39 → TQ_utils_39_equalEmptyMapKeepsThePreviousInstance
utils #40 → TQ_utils_40_equalMapKeepsThePreviousInstance
utils #41 → TQ_utils_41_changedMapValuesAreReplacedOthersReused
utils #42 → TQ_utils_42_changedListItemsAreReplacedOthersReused
utils #43 → TQ_utils_43_shorterListReusesUnchangedItems
utils #44 → TQ_utils_44_longerListReusesUnchangedItems
utils #49 → TQ_utils_49_nestedChangeReplacesEveryParentMap
utils #50 → TQ_utils_50_nestedChangeReplacesEveryParentList
utils #74 → TQ_utils_74_negativeDurationsAreRejected
utils #79 → N/A: W5-07, `initialPromise` is a JS promise of a pending query
utils #80 → N/A: W5-07, `initialPromise` is a JS promise of a pending query
utils #81 → TQ_utils_81_skipTokenFailsWithMissingQueryFunction

Wave 1 ports completed now that their Wave 2 features exist:

query #55 → TQ_query_55_initialDataDoesNotCountAsADataUpdate (now also checks isFetchedAfterMount)
queryClient #147 → TQ_queryClient_147_resetRefetchesQueriesMatchedByAStatePredicate (now uses retryOnMount = false)
queryClient #148 → TQ_queryClient_148_resetRefetchesActiveQueriesOnly (now includes the skipToken observer)
retryer #5 → TQ_retryer_5_defaultBackoffIsExponentialCappedAt30Seconds (now uses RetryPolicy.Always)

## Wave 3

Rows that needed SPEC §13 (W3-01…W3-14: query and mutation caches with events, notifyManager, Subscribable,
setEventListener, getOptimisticResult/fetchOptimistic, notifyOnChangeProps, mutation gcTime and the new client
methods). The W3 items have their own tests in `Wave3Test.kt`. Six Wave 2 SKIPPED lines above are now ported too
(mutationObserver #8-#10, queryCache #14, queryObserver #67-#68).

cacheGc #1 → TQ_cacheGc_1_clearCancelsAMutationTimer
cacheGc #2 → TQ_cacheGc_2_removeCancelsAMutationTimer
cacheGc #3 → TQ_cacheGc_3_resetAfterClearSchedulesNoMutationTimer (the observer subscribes: observers attach to a mutation only while subscribed)
focusManager #1 → TQ_focusManager_1_replacingTheEventListenerRunsThePreviousCleanup
focusManager #2 → TQ_focusManager_2_setupGetsTheFocusedSetter
focusManager #7 → TQ_focusManager_7_cleanupRunsWhenTheLastListenerLeaves
focusManager #8 → TQ_focusManager_8_setupIsKeptAfterTheLastListenerLeaves
infiniteQueryObserver #7 → TQ_infiniteQueryObserver_7_getOptimisticResultGivesTheInitialInfiniteState (DIFFERS: isFetching is true, the optimistic result always shows the mount fetch)
infiniteQueryObserver #8 → TQ_infiniteQueryObserver_8_fetchOptimisticUsesTheGivenInfiniteOptionsAfterTheQueryIsRecreated
mutation #6 → TQ_mutation_6_addingAnObserverTwiceNotifiesOnce
mutation #25 → TQ_mutation_25_throwingCacheOnSuccessRunsTheErrorPath
mutation #27 → TQ_mutation_27_throwingCacheOnSettledRunsTheErrorPathAndOnSettledAgain
mutation #29 → TQ_mutation_29_throwingErrorPathHooksAreAllReported
mutation #30 → TQ_mutation_30_mutationStaysWhileAnotherObserverRemains
mutationCache #1 → TQ_mutationCache_1_cacheOnErrorAndOnSettledRunOnAnError
mutationCache #2 → TQ_mutationCache_2_errorCallbacksAreAwaited
mutationCache #3 → TQ_mutationCache_3_cacheOnSuccessAndOnSettledRunOnSuccess
mutationCache #4 → TQ_mutationCache_4_successCallbacksAreAwaited
mutationCache #5 → TQ_mutationCache_5_cacheOnMutateRunsBeforeTheMutation
mutationCache #6 → TQ_mutationCache_6_cacheOnMutateIsAwaited
mutationCache #8 → TQ_mutationCache_8_findFiltersCorrectly
mutationCache #9 → TQ_mutationCache_9_findAllFiltersCorrectly
mutationCache #10 → TQ_mutationCache_10_unusedMutationIsRemovedAfterGcTime
mutationCache #11 → TQ_mutationCache_11_mutationIsKeptWhileAnObserverIsSubscribed
mutationCache #12 → TQ_mutationCache_12_pendingMutationIsCollectedAfterItSettles
mutationCache #13 → TQ_mutationCache_13_callbacksRunWithGcTimeZero
mutationCache #14 → TQ_mutationCache_14_clearNotifiesAfterEveryMutationIsGone
mutationCache #15 → TQ_mutationCache_15_clearKeepsMutationsAddedByRemovalListeners
mutationCache #16 → TQ_mutationCache_16_removeTakesOnlyTheTargetOutOfItsScope
mutationCache #17 → TQ_mutationCache_17_removingTheOnlyScopedMutationDropsTheScope
mutationCache #18 → TQ_mutationCache_18_removingAMissingMutationStillNotifies
mutationObserver #2 → TQ_mutationObserver_2_unsubscribeLetsTheMutationBeCollected
mutationObserver #5 → TQ_mutationObserver_5_resetLetsTheMutationBeCollected
mutationObserver #7 → TQ_mutationObserver_7_newKeyLeavesTheExistingMutationAlone
mutationObserver #16 → TQ_mutationObserver_16_sameOptionsSendNoOptionsEvent
mutationObserver #17 → TQ_mutationObserver_17_constructionIsSilentNewOptionsNotify
notifyManager #1 → TQ_notifyManager_1_defaultNotifyFunctionCallsTheCallback
notifyManager #2 → TQ_notifyManager_2_nestedBatchesDeliverOnceAfterTheOutermost
notifyManager #3 → TQ_notifyManager_3_customSchedulerIsUsed
notifyManager #4 → TQ_notifyManager_4_notifiesWhenTheBatchThrows
notifyManager #5 → TQ_notifyManager_5_customBatchNotifyFunctionWrapsTheBatch
notifyManager #6 → TQ_notifyManager_6_batchCallsPassesTheArguments
onlineManager #3 → TQ_onlineManager_3_setupGetsTheOnlineSetter
onlineManager #4 → TQ_onlineManager_4_replacingTheEventListenerRunsThePreviousCleanup
onlineManager #8 → TQ_onlineManager_8_cleanupRunsWhenTheLastListenerLeaves
onlineManager #9 → TQ_onlineManager_9_setupIsKeptAfterTheLastListenerLeaves
query #19 → TQ_query_19_aFetchStartedFromTheCacheOnSuccessIsANewFetch
queryCache #1 → TQ_queryCache_1_addedEventCarriesTheQuery
queryCache #2 → TQ_queryCache_2_listenersHearANewQuery
queryCache #3 → TQ_queryCache_3_eventsUpToTheQueryTurningStale
queryCache #4 → TQ_queryCache_4_eventCarriesTheQueryOfAFetch
queryCache #5 → TQ_queryCache_5_addedEventForAQueryWithInitialData
queryCache #6 → TQ_queryCache_6_listenerCanLimitTheCacheSize
queryCache #7 → TQ_queryCache_7_findMatchesTheExactKey
queryCache #8 → TQ_queryCache_8_findWithExactFalseMatchesAPrefix
queryCache #11 → TQ_queryCache_11_cacheOnErrorAndOnSettledRunOnAnError
queryCache #12 → TQ_queryCache_12_cacheOnSuccessAndOnSettledRunOnSuccess
queryClient #9 → TQ_queryClient_9_setQueryDefaultsReplacesTheEntryForTheSameKey
queryClient #10 → TQ_queryClient_10_clientDefaultsAreMergedIntoTheOptions
queryClient #12 → TQ_queryClient_12_defaultQueryOptionsLeavesNetworkModeUnset
queryClient #27 → TQ_queryClient_27_setQueriesDataUpdatesEveryMatchingQuery
queryClient #28 → TQ_queryClient_28_setQueriesDataAcceptsFilters
queryClient #29 → TQ_queryClient_29_setQueriesDataCreatesNoQuery
queryClient #38 → TQ_queryClient_38_ensureQueryDataRevalidatesStaleDataInTheBackground
queryClient #45 → TQ_queryClient_45_ensureInfiniteQueryDataReturnsCachedData
queryClient #46 → TQ_queryClient_46_ensureInfiniteQueryDataFetchesWhenMissing
queryClient #47 → TQ_queryClient_47_ensureInfiniteQueryDataRevalidatesStaleDataInTheBackground
queryClient #50 → TQ_queryClient_50_getQueriesDataReturnsEveryMatch
queryClient #51 → TQ_queryClient_51_getQueriesDataIsEmptyWithoutMatches
queryClient #52 → TQ_queryClient_52_getQueriesDataAcceptsFilters
queryClient #99 → TQ_queryClient_99_prefetchInfiniteQueryCachesTheFirstPage
queryClient #100 → TQ_queryClient_100_prefetchInfiniteQueryLoadsSeveralPages
queryClient #101 → TQ_queryClient_101_prefetchStopsWhenGetNextPageParamGivesNull
queryClient #104 → TQ_queryClient_104_fetchInfiniteQueryLoadsSeveralPages
queryClient #105 → TQ_queryClient_105_fetchInfiniteQueryStopsWhenGetNextPageParamGivesNull
queryClient #114 → TQ_queryClient_114_cancelWithoutRevertKeepsTheState (kept difference D30: revert = false keeps the success status, no CancelledError)
queryClient #144 → TQ_queryClient_144_resetNotifiesListeners
queryClient #159 → TQ_queryClient_159_setMutationDefaultsReplacesTheEntryForTheSameKey
queryClient #160 → TQ_queryClient_160_getMutationDefaultsReturnsOnlyMatchingDefaults
queryObserver #39 → TQ_queryObserver_39_notifyOnChangePropsFunctionNotifiesWhenAWatchedPropChanged
queryObserver #40 → TQ_queryObserver_40_notifyOnChangePropsFunctionIsSilentWhenWatchedPropsDidNotChange
queryObserver #52 → TQ_queryObserver_52_setOptionsNotifiesCacheListeners
queryObserver #64 → TQ_queryObserver_64_fetchOptimisticFetchesAndReturnsTheResult
queryObserver #65 → TQ_queryObserver_65_fetchOptimisticUsesTheGivenQueryFnAfterTheQueryIsRecreated
queryObserver #66 → TQ_queryObserver_66_fetchOptimisticReturnsCachedDataWhileTheFetchContinues
queryObserver #76 → TQ_queryObserver_76_getOptimisticResultUpdatesTheCurrentResult
subscribable #1 → TQ_subscribable_1_onSubscribeRunsWhenAListenerSubscribes
subscribable #2 → TQ_subscribable_2_onSubscribeRunsOncePerSubscribeCall
subscribable #3 → TQ_subscribable_3_onUnsubscribeRunsWhenAListenerLeaves
subscribable #4 → TQ_subscribable_4_noListenersAtFirst
subscribable #5 → TQ_subscribable_5_hasListenersWhileSubscribed
subscribable #6 → TQ_subscribable_6_noListenersAfterTheLastLeaves
subscribable #7 → TQ_subscribable_7_stillHasListenersWhileOneRemains

## Wave 4

Many queries at once (SPEC §14). Rows are in `TqQueriesObserverTest.kt`; the W4 items have their own tests in
`Wave4Test.kt`. queriesObserver #16-#20 are also listed under Wave 2.

queriesObserver #1 → TQ_queriesObserver_1_optimisticReadForAnotherListKeepsTheCurrentSnapshot
queriesObserver #2 → TQ_queriesObserver_2_resultHasEveryQuery
queriesObserver #3 → TQ_queriesObserver_3_getQueriesReturnsTheCurrentQueries
queriesObserver #4 → TQ_queriesObserver_4_updatesWhenAQueryUpdates
queriesObserver #5 → TQ_queriesObserver_5_getObserversReturnsTheChildObservers
queriesObserver #6 → TQ_queriesObserver_6_updatesWhenAQueryIsRemoved
queriesObserver #7 → TQ_queriesObserver_7_updatesWhenAQueryChangedPosition
queriesObserver #8 → TQ_queriesObserver_8_noUpdateWhenNothingChanged
queriesObserver #9 → TQ_queriesObserver_9_subscribeTriggersEveryFetch
queriesObserver #10 → TQ_queriesObserver_10_observerStaysWhileASubscriptionRemains
queriesObserver #11 → TQ_queriesObserver_11_duplicateKeysInDifferentPositions
queriesObserver #12 → TQ_queriesObserver_12_notifiesWhenResultsChangeWithoutStructuralChange
queriesObserver #13 → TQ_queriesObserver_13_addedQueriesRecomputeTheCombinedResult
queriesObserver #14 → SKIPPED: needs suspense, not in SPEC (§17)
queriesObserver #15 → SKIPPED: needs suspense, not in SPEC (§17)
queriesObserver #16 → TQ_queriesObserver_16_throwOnErrorFailureNotifiesWithAnUnchangedCombinedResult
queriesObserver #17 → TQ_queriesObserver_17_failureWithoutThrowOnErrorDoesNotNotify
queriesObserver #18 → TQ_queriesObserver_18_throwOnErrorFnReturningTrueNotifies
queriesObserver #19 → TQ_queriesObserver_19_throwOnErrorFnReturningFalseDoesNotNotify
queriesObserver #20 → TQ_queriesObserver_20_noNotificationWhileAFailedThrowOnErrorQueryRefetches
queriesObserver #21 → TQ_queriesObserver_21_removedQueriesRecomputeTheCombinedResult
queriesObserver #22 → TQ_queriesObserver_22_noStaleCombinedResultWhenAQueryUpdatesBeforeSetQueries
queriesObserver #23 → TQ_queriesObserver_23_replacedQueriesOfTheSameLengthRecomputeTheCombinedResult
queriesObserver #24 → TQ_queriesObserver_24_newCombineFunctionRecomputes
queriesObserver #25 → TQ_queriesObserver_25_combinedWithoutArgumentUsesTheOptimisticResults
queriesObserver #26 → SKIPPED: no tracked-result proxy (trackResult); Kotlin watches explicit notifyOnChangeProps (W3-14)
queriesObserver #27 → TQ_queriesObserver_27_combinedResultIsCachedWhenNothingChanged
queriesObserver #28 → TQ_queriesObserver_28_falsyCombinedResultsAreCached
queriesObserver #29 → SKIPPED: no tracked-result proxy (trackResult/trackProp); Kotlin watches explicit notifyOnChangeProps (W3-14)
queriesObserver #30 → TQ_queriesObserver_30_queryAddedWhileSubscribedIsSubscribed
queriesObserver #31 → TQ_queriesObserver_31_movedOffQueryIsNotKeptByTheObserver (native analog of the WeakRef/gc check)

Notes:
- #11: each position has its own observer and both key1 positions share one query and one fetch. The second key1
  position shows `fetching` as soon as it joins the running fetch; TanStack shows it `idle` until the fetch ends
  (one extra frame here).
- #13, #21-#25, #27, #28: `getOptimisticResult(queries, combine).combined(results)` stands in for TanStack's
  `[raw, getCombined]` tuple; #28 checks 0, -0.0, NaN, false, "", null and BigInteger.ZERO (undefined = null).


## Wave 5

Persistence (SPEC §15). Hydration rows are in `TqHydrationTest.kt`; the other rows Wave 5 unblocked are in
`TqWave5RowsTest.kt`. The W5-01…W5-06 items have their own tests in `Wave5Test.kt`. TanStack's
`JSON.stringify`/`JSON.parse` round trip is `JsonDehydratedStateCodec` in these ports.

### hydration.test.tsx (46 rows: 30 ported, 16 N/A)

hydration #1 → TQ_hydration_1_dehydrateQueryCopiesTheStateWithATimestamp
hydration #2 → TQ_hydration_2_dehydrateQuerySerializesTheData
hydration #3 → N/A: W5-07, error redaction of streamed promises (JS promise streaming)
hydration #4 → TQ_hydration_4_serializableValuesSurviveARoundTrip (Kotlin data is never null, so the `null` value case is left out)
hydration #5 → TQ_hydration_5_shouldDehydrateQueryFalseLeavesQueriesOut
hydration #6 → TQ_hydration_6_hydratedQueryUsesTheGcTimeOfTheNewClient
hydration #7 → TQ_hydration_7_hydrateDefaultOptionsReachHydratedQueries
hydration #8 → TQ_hydration_8_clientDehydrateAndHydrateDefaultsAreUsed
hydration #9 → TQ_hydration_9_clientMutationDehydrateAndHydrateDefaultsAreUsed
hydration #10 → TQ_hydration_10_complexKeysSurviveARoundTrip
hydration #11 → TQ_hydration_11_onlySuccessfulQueriesAreDehydratedByDefault
hydration #12 → TQ_hydration_12_shouldDehydrateQueryFiltersQueries
hydration #13 → TQ_hydration_13_olderHydratedDataDoesNotOverwriteTheCache
hydration #14 → TQ_hydration_14_newerHydratedDataOverwritesTheCache
hydration #15 → TQ_hydration_15_pausedMutationIsDehydratedAndContinuesAfterHydration
hydration #16 → TQ_hydration_16_shouldDehydrateMutationFalseLeavesMutationsOut
hydration #17 → TQ_hydration_17_aMutationBetweenRetriesIsNotPausedSoNotDehydrated
hydration #18 → TQ_hydration_18_emptyOrMissingPartsAreAccepted
hydration #19 → TQ_hydration_19_aFetchingQueryIsHydratedIdle
hydration #20 → TQ_hydration_20_queryMetaSurvivesARoundTrip (also listed under Wave 2)
hydration #21 → TQ_hydration_21_mutationMetaSurvivesARoundTrip (also listed under Wave 2)
hydration #22 → TQ_hydration_22_hydratingIntoARunningQueryKeepsItsFetchStatus
hydration #23 → TQ_hydration_23_mutationScopeSurvivesARoundTrip
hydration #24 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #25 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #26 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #27 → TQ_hydration_27_serializeAndDeserializeDataFromClientDefaults
hydration #28 → TQ_hydration_28_newerHydratedDataOverwritesWithDeserializeData
hydration #29 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #30 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #31 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #32 → N/A: W5-07, error redaction of streamed promises (JS promise streaming)
hydration #33 → N/A: W5-07, error redaction of streamed promises (JS promise streaming)
hydration #34 → N/A: W5-07, error redaction of streamed promises (JS promise streaming)
hydration #35 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #36 → TQ_hydration_36_infiniteQueryTypeIsDehydratedAndDataKept
hydration #37 → TQ_hydration_37_hydratedInfiniteQueryFetchesPagesAgain
hydration #38 → TQ_hydration_38_hydratedQueryIsInfinite
hydration #39 → TQ_hydration_39_refetchAfterHydrationKeepsThePagesStructure
hydration #40 → TQ_hydration_40_plainOptionsLaterDoNotMakeItAPlainQuery
hydration #41 → TQ_hydration_41_refetchAfterHydrationReloadsEveryPage
hydration #42 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #43 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #44 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #45 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #46 → N/A: W5-07, promises of pending queries (JS promise streaming)

### Other rows Wave 5 unblocked

mutation #5 → TQ_mutation_5_restoredMutationResumesWithoutOnMutate
mutation #34 → TQ_mutation_34_restoredPausedMutationContinues (TanStack `continue()` is `Mutation.resume()`)
query #15 → TQ_query_15_resetOfAHydratedQueryClearsItsData
query #49 → TQ_query_49_persisterReplacesTheQueryFunctionResult
queryClient #11 → TQ_queryClient_11_persisterDefaultsNetworkModeToOfflineFirst (also listed under Wave 2)
queryClient #13 → TQ_queryClient_13_explicitNetworkModeWinsOverThePersisterDefault (also listed under Wave 2)
queryClient #155 → TQ_queryClient_155_restoredMutationResumesWhenComingOnline (DIFFERS: Kotlin mutation defaults have no `mutationFn`, so the function comes from `setMutationDefaults` by key)
infiniteQueryBehavior #10 → TQ_infiniteQueryBehavior_10_persisterRunsOncePerInfiniteFetch
queryObserver #73 → TQ_queryObserver_73_optimisticResultIsIdleWhileRestoring (TanStack `_optimisticResults: 'isRestoring'` is `QueryClient.isRestoring`)

### initialPromise rows (W5-07)

retryer #14 → N/A: W5-07, `initialPromise` is a JS promise of a pending query
utils #79 → N/A: W5-07, `initialPromise` is a JS promise of a pending query
utils #80 → N/A: W5-07, `initialPromise` is a JS promise of a pending query

## Wave 6

Streamed queries (SPEC §16). Rows are in `TqStreamedQueryTest.kt`; the W6-01…W6-04 items have their own tests in
`Wave6Test.kt` (with the reducer race check). The stream is a Kotlin `Flow`; a JS stream that "consumes the signal"
maps to `cancelOnUnsubscribe = true` (D20), and one that ignores it maps to the default. A `persister` gets the
context it must pass on, so TanStack's pass-through `(queryFn, context) => queryFn({ ...context })` is
`{ fn, context, _ -> fn(context) }`.

streamedQuery #1 → TQ_streamedQuery_1_streamsDataFromAFlow
streamedQuery #2 → TQ_streamedQuery_2_listChunksAreKeptAsItems
streamedQuery #3 → TQ_streamedQuery_3_emptyStreamEndsWithAnEmptyList
streamedQuery #4 → TQ_streamedQuery_4_resetIsTheDefaultOnRefetch
streamedQuery #5 → TQ_streamedQuery_5_appendKeepsOldDataAndAddsChunks
streamedQuery #6 → TQ_streamedQuery_6_replaceKeepsOldDataUntilTheStreamEnds
streamedQuery #7 → TQ_streamedQuery_7_refetchCancelsTheRunningStream
streamedQuery #8 → TQ_streamedQuery_8_cancelOnUnsubscribeStopsTheStream
streamedQuery #9 → TQ_streamedQuery_9_streamContinuesAfterUnsubscribeByDefault
streamedQuery #10 → TQ_streamedQuery_10a_cancelStopsAppendWrites, TQ_streamedQuery_10b_cancelStopsReplaceWrites; with the pass-through `persister`: TQ_streamedQuery_10c_cancelStopsAppendWritesThroughAPersister, TQ_streamedQuery_10d_cancelStopsReplaceWritesThroughAPersister
streamedQuery #11 → TQ_streamedQuery_11_nonStreamedReplacementSurvivesTheOldStream
streamedQuery #12 → TQ_streamedQuery_12_newStreamSurvivesTheOldStream
streamedQuery #13 → TQ_streamedQuery_13_chunkQueuedJustBeforeCancelIsIgnored
streamedQuery #14 → TQ_streamedQuery_14_noStreamStartsAfterCancelDuringADelayedQueryFn (case `queryFn`), TQ_streamedQuery_14b_noStreamStartsAfterCancelDuringADelayedPersister (case `persister`)
streamedQuery #15 → N/A: JS lazy AbortSignal getter
streamedQuery #16 → TQ_streamedQuery_16_customReducer
streamedQuery #17 → TQ_streamedQuery_17_customReducerWithInitialValue
streamedQuery #18 → N/A: query data is non-null in Kotlin (`TData : Any`), so a reducer cannot return null
streamedQuery #19 → TQ_streamedQuery_19_resetRefetchErrorKeepsInitialData
streamedQuery #20 → TQ_streamedQuery_20_fetchAfterAnInitialErrorResetsInResetMode
streamedQuery #21 → TQ_streamedQuery_21_resetGoesBackToInitialDataAfterAnInitialError
streamedQuery #22 → TQ_streamedQuery_22_replaceCallsTheReducerOncePerChunk

## Summary

Each TanStack row counted once (471 rows listed above). A ported row with a noted difference (DIFFERS, or
queryClient #114 under D30) counts as ported.

| Class | Rows | Which |
|---|---|---|
| Ported | 436 | Every row with a test name above |
| Kept difference D30 (incl. D08/D30) | 7 | infiniteQueryBehavior #3, mutation #8, #9, queryClient #41, #157, retryer #6, timeoutManager #2 |
| Kept difference D05 | 2 | mutationObserver #14, #15 (a throwing per-call hook is ignored) |
| Kept difference D34 | 0 | D34 has no skipped row; queriesObserver #31 is ported as its native analog |
| N/A | 21 | hydration (16 rows, W5-07 JS promise streaming), retryer #14, utils #79, #80 (`initialPromise`), streamedQuery #15 (lazy AbortSignal getter), #18 (data is never null) |
| Still skipped: suspense, not in SPEC (§17) | 2 | queriesObserver #14, #15 |
| Still skipped: no tracked-result proxy (W3-14 explicit props) | 2 | queriesObserver #26, #29 |
| Still skipped: select on infinite queries (D16) | 1 | infiniteQueryObserver #1 |
| **Total** | **471** | |

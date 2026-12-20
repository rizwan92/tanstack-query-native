# Swift port of TanStack tests (Wave 1)

One line per PORT or DIFFERS row in `conformance/tanstack/`. Tests live in `swift/Tests/QueryNativeTests/TanStack/`.

cacheGc #4 → test_TQ_cacheGc_4_onlyReplacementTimerAfterRemovedFetchSettles
cacheGc #5 → test_TQ_cacheGc_5_unsubscribeAfterClearLeavesRemovedQueryWithoutTimer
cacheGc #6 → test_TQ_cacheGc_6_unsubscribeInsideCancellationDuringClearLeavesNoTimer
focusManager #9 → test_TQ_focusManager_9_listenersFireOnlyOnChange
infiniteQueryBehavior #2 → test_TQ_infiniteQueryBehavior_2_maxPagesLimitsPages
infiniteQueryBehavior #3 → SKIPPED: kept native difference D30 (a plain cancel never leaves a CancelledError in the state)
infiniteQueryBehavior #4 → test_TQ_infiniteQueryBehavior_4_cancelledRefetchFetchesNoMorePages
infiniteQueryBehavior #6 → test_TQ_infiniteQueryBehavior_6_pageErrorWithRetryRetriesOnlyThatPage
infiniteQueryBehavior #7 → test_TQ_infiniteQueryBehavior_7_nilInitialPageParamStillFetches
infiniteQueryBehavior #8 → test_TQ_infiniteQueryBehavior_8_refetchKeepsStoredNilFirstParam
infiniteQueryBehavior #9 → test_TQ_infiniteQueryBehavior_9_nilNextParamFetchesNothing
infiniteQueryObserver #3 → test_TQ_infiniteQueryObserver_3_paramFunctionsReceiveCurrentPageParams
infiniteQueryObserver #4 → test_TQ_infiniteQueryObserver_4_emptyPagesNeverCallParamFunctions
mutation #1 → test_TQ_mutation_1_nilVariablesArePassedThrough
mutation #3 → test_TQ_mutation_3_successStateSequence
mutation #4 → test_TQ_mutation_4_errorStateSequence
mutation #8 → SKIPPED: kept native difference D30 (per-call mutate hooks run even with no subscriber)
mutation #9 → SKIPPED: kept native difference D30 (per-call mutate hooks run even with no subscriber)
mutation #10 → test_TQ_mutation_10_runningMutationSeesUpdatedHooks
mutation #13 → test_TQ_mutation_13_nextScopedMutationStartsWhileUnfocused
mutation #14 → test_TQ_mutation_14_nextScopedMutationWaitsWhileOffline
mutation #15 → test_TQ_mutation_15_resumeDoesNotStartQueuedScopedMutationEarly
mutation #16 → test_TQ_mutation_16_queuedMutationStaysPausedWhenOnMutateEndsEarly
mutation #17 → test_TQ_mutation_17_unpausesWhenBackOnlineDuringOnMutate
mutation #19 → test_TQ_mutation_19_scopesRunInParallelSerialWithin
mutation #26 → test_TQ_mutation_26_throwingOnSuccessRunsOnError
mutation #28 → test_TQ_mutation_28_throwingOnSettledRunsErrorPathAndReportsSecondThrow
mutation #33 → test_TQ_mutation_33_settledMutationIsNotReExecuted
mutationCache #7 → test_TQ_mutationCache_7_onMutateRunsBeforeAnyScheduling
mutationObserver #3 → test_TQ_mutationObserver_3_resubscribingReattachesToInFlightMutation
mutationObserver #4 → test_TQ_mutationObserver_4_resubscribingPicksUpSettledMutation
mutationObserver #6 → test_TQ_mutationObserver_6_changingMutationKeyResetsObserver
mutationObserver #14 → SKIPPED: not expressible in Swift: per-call hooks are non-throwing closures, so D05 (a throwing per-call hook is ignored) holds by type
mutationObserver #15 → SKIPPED: not expressible in Swift: per-call hooks are non-throwing closures, so D05 (a throwing per-call hook is ignored) holds by type
mutationObserver #18 → test_TQ_mutationObserver_18_mutateInsideOnSuccessKeepsFirstOnSettled
mutationObserver #19 → test_TQ_mutationObserver_19_mutateInsideOnErrorKeepsFirstOnSettled
onlineManager #11 → test_TQ_onlineManager_11_listenersFireOncePerChange
query #1 → test_TQ_query_1_cancelledRetryDoesNotPauseReplacement
query #2 → test_TQ_query_2_cancelledQueryIsCollectedAfterGcTime
query #6 → test_TQ_query_6_cancellingPausedQueryThrowsCancellation
query #7 → test_TQ_query_7_optInCancelsPausedInitialFetchOnLastUnsubscribe
query #8 → test_TQ_query_8_optInCancelOnUnsubscribeGivesFetchQueryOldData
query #9 → test_TQ_query_9_queryFnGetsContextWithKey
query #11 → test_TQ_query_11_optInCancelStopsFetchWhenLastObserverLeaves
query #12 → test_TQ_query_12_cancelReachesTheRunningFunctionOnce
query #13 → test_TQ_query_13_noRetryAfterExplicitCancel
query #14 → test_TQ_query_14_resetWhilePendingIsNotAnError
query #16 → test_TQ_query_16_cancelledQueryCanBeRefetched
query #17 → test_TQ_query_17_cancellingResolvedQueryHasNoEffect
query #18 → test_TQ_query_18_cancellingRejectedQueryKeepsItsError
query #20 → test_TQ_query_20_statusStaysErrorWhileRefetching
query #21 → test_TQ_query_21_gcTimeZeroRemovesOnUnsubscribe
query #25 → test_TQ_query_25_observerCountTracksSubscriptions
query #31 → test_TQ_query_31_addingAnObserverTwiceCountsOnce
query #32 → test_TQ_query_32_removingUnknownObserverIsHarmless
query #33 → test_TQ_query_33_remainingObserversNotifiedWhenOneLeavesDuringUpdate
query #34 → test_TQ_query_34_secondInvalidateChangesNothing
query #35 → test_TQ_query_35_joiningRunningFetchEmitsNoExtraUpdate
query #41 → test_TQ_query_41_initialDataUpdatedAtZeroIsKept
query #42 → test_TQ_query_42_neverFetchedQueryIsCollected
query #43 → test_TQ_query_43_optInCancelRevertsToIdleAndNextObserverRefetches
query #54 → test_TQ_query_54_revertAfterUnsubscribeDoesNotOverrideNewFetch
query #55 → test_TQ_query_55_initialDataDoesNotCountAsDataUpdate
queryCache #9 → test_TQ_queryCache_9_filtersMatchCorrectly
queryCache #15 → test_TQ_queryCache_15_removingStaleInstanceIsNoOp
queryClient #1 → test_TQ_queryClient_1_clientDefaultQueryFnIsUsed
queryClient #3 → test_TQ_queryClient_3_defaultOptionsAreReadable
queryClient #4 → test_TQ_queryClient_4_setQueryDefaultsDoesNotFetch
queryClient #7 → test_TQ_queryClient_7_defaultsForLongerKeyDoNotApplyToShorterKey
queryClient #8 → test_TQ_queryClient_8_defaultsApplyToObservers
queryClient #15 → test_TQ_queryClient_15_keyWithNullPartCanBeSetTwice
queryClient #26 → test_TQ_queryClient_26_setQueryDataKeepsFetchingStatus
queryClient #34 → test_TQ_queryClient_34_getQueryDataIsExact
queryClient #36 → test_TQ_queryClient_36_ensureQueryDataReturnsFalsyCachedData
queryClient #39 → test_TQ_queryClient_39_ensureQueryDataUsesInitialData
queryClient #57 → test_TQ_queryClient_57_fetchQueryWithGcTimeZeroIsRemoved
queryClient #58 → test_TQ_queryClient_58_fetchQueryWithInfiniteGcTimeIsKept
queryClient #59 → test_TQ_queryClient_59_fetchQueryDoesNotForceFetch
queryClient #60 → test_TQ_queryClient_60_fetchQueryFetchesOnlyWhenOlderThanStaleTime
queryClient #65 → test_TQ_queryClient_65_fetchQueryIgnoresEnabledFalse
queryClient #68 → test_TQ_queryClient_68_staleInitialDataIsFetchedOver
queryClient #76 → test_TQ_queryClient_76_queryWithGcTimeZeroIsRemoved
queryClient #77 → test_TQ_queryClient_77_queryWithInfiniteGcTimeIsKept
queryClient #78 → test_TQ_queryClient_78_queryDoesNotForceFetch
queryClient #79 → test_TQ_queryClient_79_queryFetchesOnlyWhenOlderThanStaleTime
queryClient #87 → test_TQ_queryClient_87_fetchInfiniteQueryReturnsFirstPage
queryClient #89 → test_TQ_queryClient_89_infiniteQueryReturnsFirstPage
queryClient #90 → test_TQ_queryClient_90_infiniteQueryIgnoresEnabledFalse
queryClient #103 → test_TQ_queryClient_103_prefetchedInfiniteQueryIsCached
queryClient #108 → test_TQ_queryClient_108_prefetchedQueryIsCollectedAfterGcTime
queryClient #111 → test_TQ_queryClient_111_fetchedQueryIsCollectedAfterGcTime
queryClient #112 → test_TQ_queryClient_112_removeQueriesWithExact
queryClient #113 → test_TQ_queryClient_113_cancelRevertsAndCallerGetsOldData
queryClient #116 → test_TQ_queryClient_116_disabledOnlyObserversAreSkipped
queryClient #117 → test_TQ_queryClient_117_oneEnabledObserverIsEnough
queryClient #118 → test_TQ_queryClient_118_refetchQueriesWithoutArgumentsRefetchesAll
queryClient #119 → test_TQ_queryClient_119_refetchActiveFreshQueries
queryClient #120 → test_TQ_queryClient_120_refetchStaleQueries
queryClient #121 → test_TQ_queryClient_121_refetchStaleActiveWithoutCancelJoins
queryClient #122 → test_TQ_queryClient_122_refetchQueriesWithoutFilterRefetchesActiveAndInactive
queryClient #123 → test_TQ_queryClient_123_refetchQueriesTypeAll
queryClient #125 → test_TQ_queryClient_125_refetchQueriesTypeInactive
queryClient #127 → test_TQ_queryClient_127_pausedRefetchReturnsAtOnce
queryClient #129 → test_TQ_queryClient_129_networkModeAlwaysRefetchesOffline
queryClient #136 → test_TQ_queryClient_136_invalidateAllSkipsDisabledInactiveQueries
queryClient #147 → test_TQ_queryClient_147_resetQueriesWithStateDependentPredicate
queryClient #148 → test_TQ_queryClient_148_resetQueriesRefetchesActiveEnabledQueries
queryClient #152 → test_TQ_queryClient_152_pausedMutationsResumeInParallel
queryClient #153 → test_TQ_queryClient_153_sameScopeResumesOneAfterTheOther
queryClient #154 → test_TQ_queryClient_154_resumeWhileOfflineStaysPausedThenRunsOnReconnect
queryClient #156 → test_TQ_queryClient_156_reconnectRefetchesQueriesAfterMutationsSettle
queryClient #157 → SKIPPED: kept native difference D30 (mount()/unmount() stay idempotent, no mount counting)
queryObserver #3 → test_TQ_queryObserver_3_goesThroughPendingEvenForInstantFunction
queryObserver #4 → test_TQ_queryObserver_4_readsLatestDataAfterSubscribing
queryObserver #6 → test_TQ_queryObserver_6_disabledIsNotRefetchedByInvalidateAll
queryObserver #8 → test_TQ_queryObserver_8_enabledWhileUnsubscribedFetchesOnResubscribe
queryObserver #12 → test_TQ_queryObserver_12_resubscribeReadsLatestDataWithoutRefetch
queryObserver #13 → test_TQ_queryObserver_13_notifiesWhenSwitchingQuery
queryObserver #15 → test_TQ_queryObserver_15_refetchReturnsSelectedData
queryObserver #17 → test_TQ_queryObserver_17_selectorRunsAgainWhenDataChanges
queryObserver #18 → test_TQ_queryObserver_18_selectorRunsAgainWhenSelectorChanges
queryObserver #31 → test_TQ_queryObserver_31_constructingDoesNotFetch
queryObserver #32 → test_TQ_queryObserver_32_watchesQueryWithoutQueryFunction
queryObserver #33 → test_TQ_queryObserver_33_setOptionsOnDisabledObserverThenExternalFetch
queryObserver #35 → test_TQ_queryObserver_35_unsubscribingStopsRetries
queryObserver #44 → test_TQ_queryObserver_44_exposesItsCurrentQuery
queryObserver #46 → test_TQ_queryObserver_46_noPollingInBackground
queryObserver #50 → test_TQ_queryObserver_50_placeholderFunctionGetsPreviousRawDataWithSelect
queryObserver #53 → test_TQ_queryObserver_53_disabledObserverIsNotStale
queryObserver #54 → test_TQ_queryObserver_54_disabledObserverSchedulesNoTimers
queryObserver #72 → test_TQ_queryObserver_72_focusRefetchesAfterBackgroundError
queryObserver #77 → test_TQ_queryObserver_77_resubscribeMidFetchCallsFunctionOnce
queryObserver #78 → test_TQ_queryObserver_78_optInCancelRefetchesOnResubscribe
queryObserver #79 → test_TQ_queryObserver_79_placeholderKeptWhenSelectMapsToNil
removable #1 → test_TQ_removable_1_defaultGcTimeIsFiveMinutes
removable #3 → test_TQ_removable_3_explicitSmallerGcTimeIsUsed
removable #7 → test_TQ_removable_7_infiniteGcTimeSchedulesNothing
removable #8 → test_TQ_removable_8_rescheduleReplacesThePreviousTimer
removable #12 → test_TQ_removable_12_removedQueryClearsItsTimer
retryer #4 → test_TQ_retryer_4_synchronousThrowIsRetried
retryer #5 → test_TQ_retryer_5_defaultBackoffIsExponentialCappedAt30s
retryer #6 → SKIPPED: kept native difference D30 (a plain cancel never leaves a CancelledError in the state)
retryer #7 → test_TQ_retryer_7_cancelAfterSuccessIsNoOp
retryer #8 → test_TQ_retryer_8_leavingRejectsPendingRetryWithLastError
retryer #9 → test_TQ_retryer_9_resubscribingBeforeTheRetryContinuesIt
subscribable #8 → N/A for Swift: closures have no identity, so a listener set cannot de-duplicate them (D23)
timeoutManager #2 → SKIPPED: kept native difference D30 (time comes from QueryClock, not a timeout provider)
utils #21 → test_TQ_utils_21_partialMatchWhenAIncludesB
utils #22 → test_TQ_utils_22_noMatchWhenADoesNotIncludeB
utils #24 → test_TQ_utils_24_shorterKeyDoesNotMatchLongerFilter
utils #25 → test_TQ_utils_25_nullPartDoesNotMatchValue
utils #26 → test_TQ_utils_26_nestedNullDoesNotMatchValue
utils #27 → test_TQ_utils_27_valueDoesNotMatchNullFilter
utils #28 → test_TQ_utils_28_nestedValueDoesNotMatchNullFilter
utils #30 → test_TQ_utils_30_listDoesNotMatchEmptyMap
utils #56 → test_TQ_utils_56_mutationWithoutKeyNeverMatchesKeyFilter
utils #60 → test_TQ_utils_60_appendKeepsLastMaxWhenAlreadyOverMax
utils #61 → test_TQ_utils_61_appendWithMaxZeroKeepsAll
utils #65 → test_TQ_utils_65_prependKeepsFirstMaxWhenAlreadyOverMax
utils #66 → test_TQ_utils_66_prependWithMaxZeroKeepsAll
utils #71 → test_TQ_utils_71_nestedMapKeyOrderDoesNotMatter

## Wave 2

FEATURE rows that need SPEC §12 features, and Wave 1 tests completed with them. Tests live in ; the W2 item tests are in .

focusManager #8 → test_TQ_focusManager_8_setupKeptAfterLastListenerLeaves (ported in Wave 3)
hydration #20 → SKIPPED: needs Wave 5 (hydration)
hydration #21 → SKIPPED: needs Wave 5 (hydration)
infiniteQueryObserver #1 → SKIPPED: needs select on infinite observers (D16, not in SPEC §12)
infiniteQueryObserver #2 → test_TQ_infiniteQueryObserver_2_metaPassedToQueryFn
mutation #11 → test_TQ_mutation_11_retryWaitsWhileUnfocused
mutation #29 → test_TQ_mutation_29_errorPathHookErrorsAreReportedSeparately (ported in Wave 3)
mutationObserver #8 → test_TQ_mutationObserver_8_metaChangeLeavesSuccessfulMutation
mutationObserver #9 → test_TQ_mutationObserver_9_metaUpdatedBetweenMutationsIsPerMutation
mutationObserver #10 → test_TQ_mutationObserver_10_metaChangeLeavesRejectedMutation
mutationObserver #11 → test_TQ_mutationObserver_11_metaChangeUpdatesPendingMutation
notifyManager #5 → test_TQ_notifyManager_5_customBatchNotifyFunction (ported in Wave 3)
notifyManager #6 → test_TQ_notifyManager_6_batchCallsSchedulesWithArguments (ported in Wave 3)
onlineManager #9 → test_TQ_onlineManager_9_setupKeptAfterLastListenerLeaves (ported in Wave 3)
queriesObserver #15 → SKIPPED: needs Wave 4 (QueriesObserver)
queriesObserver #16 → SKIPPED: needs Wave 4 (QueriesObserver)
queriesObserver #17 → SKIPPED: needs Wave 4 (QueriesObserver)
queriesObserver #18 → SKIPPED: needs Wave 4 (QueriesObserver)
queriesObserver #19 → SKIPPED: needs Wave 4 (QueriesObserver)
queriesObserver #20 → SKIPPED: needs Wave 4 (QueriesObserver)
queriesObserver #24 → SKIPPED: needs Wave 4 (QueriesObserver)
queriesObserver #28 → SKIPPED: needs Wave 4 (QueriesObserver)
query #4 → test_TQ_query_4_retryContinuesAfterFocusReturns
query #26 → test_TQ_query_26_queryStoresMeta
query #27 → test_TQ_query_27_metaReplacedByLaterOptions
query #28 → test_TQ_query_28_metaFromQueryDefaults
query #29 → test_TQ_query_29_metaInQueryFunctionContext
query #40 → test_TQ_query_40_initialDataUpdatedAtFunctionIsCalled
query #48 → test_TQ_query_48_throwingStructuralSharingGivesErrorStatus
query #52 → test_TQ_query_52_initialDataFunctionCalledOnce
query #55 → test_TQ_query_55_initialDataDoesNotCountAsDataUpdate (completed: isFetchedAfterMount)
queryCache #5 → test_TQ_queryCache_5_addedEventForQueryWithInitialData (ported in Wave 3)
queryCache #13 → test_TQ_queryCache_13_queryHashComputedFromKey
queryCache #14 → test_TQ_queryCache_14_providedHashIsUsed
queryClient #11 → SKIPPED: needs Wave 5 (persister)
queryClient #13 → SKIPPED: needs Wave 5 (persister)
queryClient #16 → test_TQ_queryClient_16_setQueryDataUsesDefaultKeyHashFn
queryClient #24 → test_TQ_queryClient_24_structuralSharingFalseStoresNewInstance
queryClient #25 → test_TQ_queryClient_25_customStructuralSharingFunction
queryClient #28 → test_TQ_queryClient_28_setQueriesDataAcceptsFilters (ported in Wave 3)
queryClient #38 → test_TQ_queryClient_38_ensureQueryDataRevalidatesStaleInBackground (ported in Wave 3)
queryClient #40 → test_TQ_queryClient_40_ensureQueryDataReturnsCachedData
queryClient #41 → test_TQ_queryClient_41_ensureQueryDataReturnsFalsyCachedData
queryClient #42 → test_TQ_queryClient_42_staticFetchesWhenMissing
queryClient #43 → test_TQ_queryClient_43_staticWithInitialDataDoesNotFetch
queryClient #44 → test_TQ_queryClient_44_secondCallWithZeroStaleTimeRevalidatesStaticData
queryClient #47 → test_TQ_queryClient_47_ensureInfiniteQueryDataRevalidatesStaleInBackground (ported in Wave 3)
queryClient #48 → test_TQ_queryClient_48_staticInfiniteReturnsCachedData
queryClient #49 → test_TQ_queryClient_49_staticInfiniteFetchesWhenMissing
queryClient #52 → test_TQ_queryClient_52_getQueriesDataAcceptsFilters (ported in Wave 3)
queryClient #56 → test_TQ_queryClient_56_fetchQueryStaticIgnoresInvalidation
queryClient #61 → test_TQ_queryClient_61_fetchQueryAllowsNewMeta
queryClient #66 → test_TQ_queryClient_66_fetchesWhenDisabledByCallback
queryClient #67 → test_TQ_queryClient_67_fetchesWhenDisabledAndAppliesSelect
queryClient #69 → test_TQ_queryClient_69_skipWithoutCacheThrowsAndDoesNotSelect
queryClient #70 → test_TQ_queryClient_70_skipReturnsCachedDataWithSelect
queryClient #71 → test_TQ_queryClient_71_skipAndDisabledReturnCachedData
queryClient #72 → test_TQ_queryClient_72_skipWithoutCacheThrows
queryClient #73 → test_TQ_queryClient_73_fetchesWhenEnabledCallbackReturnsFalse
queryClient #74 → test_TQ_queryClient_74_fetchesWhenEnabledCallbackTrueAndStale
queryClient #75 → test_TQ_queryClient_75_queryStaticIgnoresInvalidation
queryClient #80 → test_TQ_queryClient_80_staleTimeFunctionEvaluatedOnce
queryClient #81 → test_TQ_queryClient_81_queryAllowsNewMeta
queryClient #84 → test_TQ_queryClient_84_selectAppliedToFreshCachedData
queryClient #85 → test_TQ_queryClient_85_selectAppliedToFetchedData
queryClient #91 → test_TQ_queryClient_91_infiniteFetchesWhenDisabledAndAppliesSelect
queryClient #92 → test_TQ_queryClient_92_infiniteSkipReturnsCachedDataWithSelect
queryClient #93 → test_TQ_queryClient_93_infiniteSkipWithoutCacheThrowsAndDoesNotSelect
queryClient #94 → test_TQ_queryClient_94_infiniteSkipWithoutCacheThrows
queryClient #95 → test_TQ_queryClient_95_infiniteStaleTimeFunctionRefetchesWhenStale
queryClient #96 → test_TQ_queryClient_96_infiniteStaticIgnoresInvalidation
queryClient #97 → test_TQ_queryClient_97_selectOnInfiniteQueryData
queryClient #126 → test_TQ_queryClient_126_refetchQueriesThrowsWithThrowOnError
queryClient #128 → test_TQ_queryClient_128_pausedRefetchWithThrowOnErrorThenClearIsSilent
queryClient #130 → test_TQ_queryClient_130_refetchQueriesSkipsStaticQueries
queryClient #137 → test_TQ_queryClient_137_invalidateAllSkipsInactiveSkipQueries
queryClient #140 → test_TQ_queryClient_140_invalidateRefetchesStaticQueryWithoutData
queryClient #141 → test_TQ_queryClient_141_invalidateSkipsStaticQueries
queryClient #142 → test_TQ_queryClient_142_resetRefetchesActiveStaticQueries
queryClient #143 → test_TQ_queryClient_143_resetToInitialDataDoesNotRefetchStatic
queryClient #147 → test_TQ_queryClient_147_resetQueriesWithStateDependentPredicate (completed: retryOnMount false)
queryClient #148 → test_TQ_queryClient_148_resetQueriesRefetchesActiveEnabledQueries (completed: skipToken observer)
queryObserver #1 → test_TQ_queryObserver_1_selectRunsAgainWhenThrowingInputComesBack
queryObserver #9 → test_TQ_queryObserver_9_enabledCallbackFlippedThenUnsubscribedIsNotRefetched
queryObserver #10 → test_TQ_queryObserver_10_enabledCallbackFlippedWhileSubscribedIsRefetched
queryObserver #11 → test_TQ_queryObserver_11_enabledCallbackIsReadOnEveryInvalidation
queryObserver #19 → test_TQ_queryObserver_19_selectNotRerunWhenDataAndSelectUnchanged
queryObserver #20 → test_TQ_queryObserver_20_selectNotRerunWhenRefetchedDataIsEqual
queryObserver #21 → test_TQ_queryObserver_21_cachedSelectErrorKeepsResultStable
queryObserver #22 → test_TQ_queryObserver_22_throwingSelectStaysErrorAcrossRefetch
queryObserver #23 → test_TQ_queryObserver_23_throwingSelectOnPlaceholderIsNotPlaceholder
queryObserver #24 → test_TQ_queryObserver_24_selectErrorKeepsLastSelectedData
queryObserver #25 → test_TQ_queryObserver_25_selectErrorDoesNotLeakIntoAnotherQuery
queryObserver #26 → test_TQ_queryObserver_26_selectErrorDoesNotLeakThroughPlaceholder
queryObserver #27 → test_TQ_queryObserver_27_resetClearsSelectError
queryObserver #30 → test_TQ_queryObserver_30_enabledCallbackFalseDoesNotFetch
queryObserver #37 → test_TQ_queryObserver_37_refetchIntervalFunction
queryObserver #38 → test_TQ_queryObserver_38_refetchIntervalFunctionGetsTheQuery
queryObserver #39 → test_TQ_queryObserver_39_functionPropsThatChangedNotify (ported in Wave 3)
queryObserver #40 → test_TQ_queryObserver_40_functionPropsThatDidNotChangeDoNotNotify (ported in Wave 3)
queryObserver #45 → test_TQ_queryObserver_45_refetchThrowsWithThrowOnError
queryObserver #49 → test_TQ_queryObserver_49_placeholderFunctionGetsPreviousQueryWithSelect
queryObserver #51 → test_TQ_queryObserver_51_memoisedSelectAcrossQueriesWithPreviousPlaceholder
queryObserver #56 → test_TQ_queryObserver_56_staleTimeFunction
queryObserver #57 → test_TQ_queryObserver_57_staticStaleTimeIsNeverStale
queryObserver #61 → test_TQ_queryObserver_61_focusFunctionReturningTrue
queryObserver #62 → test_TQ_queryObserver_62_focusFunctionReturningFalse
queryObserver #63 → test_TQ_queryObserver_63_focusFunctionReturningAlwaysEvenWhenFresh
queryObserver #67 → test_TQ_queryObserver_67_errorIsWatchedWithThrowOnError (ported in Wave 3)
queryObserver #68 → test_TQ_queryObserver_68_errorIsNotWatchedWithoutThrowOnError (ported in Wave 3)
queryObserver #69 → test_TQ_queryObserver_69_retryOnMountFalseDoesNotRefetchErroredQuery
queryObserver #70 → test_TQ_queryObserver_70_staticBlocksRefetchOnMountAlways
queryObserver #71 → test_TQ_queryObserver_71_staticBlocksFocusRefetchAfterBackgroundError
queryObserver #74 → test_TQ_queryObserver_74_isEnabledFollowsEnabledFunction
queryObserver #75 → test_TQ_queryObserver_75_isEnabledIsTrueByDefault
retryer #1 → test_TQ_retryer_1_cancelledRetryDoesNotPauseOffline
retryer #1 → test_TQ_retryer_1_cancelledRetryDoesNotPauseUnfocused
retryer #12 → test_TQ_retryer_12_offlineFirstRunsOnceThenPausesRetry
retryer #13 → test_TQ_retryer_13_canFetchFollowsNetworkAndMode
streamedQuery #19 → SKIPPED: needs Wave 4+ (streamedQuery)
streamedQuery #21 → SKIPPED: needs Wave 4+ (streamedQuery)
utils #1 → test_TQ_utils_1_customHashFunctionFromOptions
utils #35 → test_TQ_utils_35_equalArrayKeepsPrevious
utils #36 → test_TQ_utils_36_subsetArrayIsNew
utils #37 → test_TQ_utils_37_supersetArrayIsNew
utils #38 → test_TQ_utils_38_equalEmptyArrayKeepsPrevious
utils #39 → test_TQ_utils_39_equalEmptyObjectKeepsPrevious
utils #40 → test_TQ_utils_40_equalObjectKeepsPrevious
utils #41 → SKIPPED: needs partial structural sharing (replaceEqualDeep inside changed values; SPEC §13 not planned)
utils #42 → SKIPPED: needs partial structural sharing (replaceEqualDeep inside changed values; SPEC §13 not planned)
utils #43 → SKIPPED: needs partial structural sharing (replaceEqualDeep inside changed values; SPEC §13 not planned)
utils #44 → SKIPPED: needs partial structural sharing (replaceEqualDeep inside changed values; SPEC §13 not planned)
utils #49 → SKIPPED: needs partial structural sharing (replaceEqualDeep inside changed values; SPEC §13 not planned)
utils #50 → SKIPPED: needs partial structural sharing (replaceEqualDeep inside changed values; SPEC §13 not planned)
utils #74 → test_TQ_utils_74_negativeTimeoutIsInvalid
utils #79 → SKIPPED: needs Wave 5 (initialPromise)
utils #80 → SKIPPED: needs Wave 5 (initialPromise)
utils #81 → test_TQ_utils_81_skipQueryFunctionGivesMissingQueryFnError

## Wave 3

Rows unblocked by SPEC §13 (cache API). Tests live in `swift/Tests/QueryNativeTests/TanStack/TQ*Wave3Tests.swift`; the W3 item tests are in `swift/Tests/QueryNativeTests/Wave3Tests.swift`.

cacheGc #1 → test_TQ_cacheGc_1_clearCancelsMutationTimer
cacheGc #2 → test_TQ_cacheGc_2_removeCancelsMutationTimer
cacheGc #3 → test_TQ_cacheGc_3_resetAfterClearSchedulesNoTimer
focusManager #1 → test_TQ_focusManager_1_replacingEventListenerRunsPreviousCleanup
focusManager #2 → test_TQ_focusManager_2_setupGetsSetFocused
focusManager #7 → test_TQ_focusManager_7_cleanupRunsWhenLastListenerLeaves (the event source counts add/remove instead of window listeners)
focusManager #8 → test_TQ_focusManager_8_setupKeptAfterLastListenerLeaves
infiniteQueryObserver #7 → test_TQ_infiniteQueryObserver_7_getOptimisticResultGivesInitialState (optimistic result: `isFetching` true)
infiniteQueryObserver #8 → test_TQ_infiniteQueryObserver_8_fetchOptimisticUsesGivenOptionsAfterQueryRecreated
mutation #6 → test_TQ_mutation_6_addingSameObserverTwiceSendsOneEvent
mutation #25 → test_TQ_mutation_25_throwingGlobalOnSuccessRunsOnErrorPath
mutation #27 → test_TQ_mutation_27_throwingGlobalOnSettledRunsGlobalOnSettledTwice
mutation #29 → test_TQ_mutation_29_errorPathHookErrorsAreReportedSeparately (hook errors go to `errorHandler`, D21)
mutation #30 → test_TQ_mutation_30_keptWhileAnotherObserverRemains
mutationCache #1 → test_TQ_mutationCache_1_cacheOnErrorAndOnSettledWithMutation
mutationCache #2 → test_TQ_mutationCache_2_errorCallbacksAreAwaitedBeforeOptionHooks
mutationCache #3 → test_TQ_mutationCache_3_cacheOnSuccessAndOnSettledWithMutation
mutationCache #4 → test_TQ_mutationCache_4_successCallbacksAreAwaitedBeforeOptionHooks
mutationCache #5 → test_TQ_mutationCache_5_cacheOnMutateGetsVariablesAndMutation
mutationCache #6 → test_TQ_mutationCache_6_cacheOnMutateIsAwaitedBeforeOptionOnMutate
mutationCache #8 → test_TQ_mutationCache_8_findFiltersCorrectly
mutationCache #9 → test_TQ_mutationCache_9_findAllFiltersCorrectly
mutationCache #10 → test_TQ_mutationCache_10_unusedMutationRemovedAfterGcTime
mutationCache #11 → test_TQ_mutationCache_11_notRemovedWhileObserverSubscribed
mutationCache #12 → test_TQ_mutationCache_12_pendingMutationCollectedAfterItFinishes
mutationCache #13 → test_TQ_mutationCache_13_gcTimeZeroStillRunsCallbacks
mutationCache #14 → test_TQ_mutationCache_14_clearSendsRemovedPerMutationAfterAllAreGone
mutationCache #15 → test_TQ_mutationCache_15_mutationsAddedByRemovalListenersSurviveClear
mutationCache #16 → test_TQ_mutationCache_16_removeDropsOnlyThatMutationFromItsScope
mutationCache #17 → test_TQ_mutationCache_17_removingOnlyScopedMutationDeletesScope
mutationCache #18 → test_TQ_mutationCache_18_removingAbsentMutationStillSendsRemoved
mutationObserver #2 → test_TQ_mutationObserver_2_unsubscribeLetsMutationBeCollected
mutationObserver #5 → test_TQ_mutationObserver_5_resetLetsMutationBeCollected
mutationObserver #7 → test_TQ_mutationObserver_7_keyChangeLeavesExistingMutationAlone
mutationObserver #16 → test_TQ_mutationObserver_16_sameOptionsSendNoOptionsEvent
mutationObserver #17 → test_TQ_mutationObserver_17_noEventOnCreationOneOnChangedOptions
notifyManager #1 → test_TQ_notifyManager_1_scheduleRunsCallbackWithDefaultScheduler
notifyManager #2 → test_TQ_notifyManager_2_nestedBatchesRunEachCallbackOnce
notifyManager #3 → test_TQ_notifyManager_3_customSchedulerDecidesWhenToFlush
notifyManager #4 → test_TQ_notifyManager_4_flushesWhenBatchThrows
notifyManager #5 → test_TQ_notifyManager_5_customBatchNotifyFunction
notifyManager #6 → test_TQ_notifyManager_6_batchCallsSchedulesWithArguments
onlineManager #3 → test_TQ_onlineManager_3_setupGetsSetOnline
onlineManager #4 → test_TQ_onlineManager_4_replacingEventListenerRunsPreviousCleanup
onlineManager #8 → test_TQ_onlineManager_8_cleanupRunsWhenLastListenerLeaves (the event source counts add/remove instead of window listeners)
onlineManager #9 → test_TQ_onlineManager_9_setupKeptAfterLastListenerLeaves
query #19 → test_TQ_query_19_cacheOnSuccessCanStartNewFetch (checks a second fetch instead of `query.promise`)
queryCache #1 → test_TQ_queryCache_1_listenerGetsAddedEventWithQuery
queryCache #2 → test_TQ_queryCache_2_addedEventOnFirstFetch
queryCache #3 → test_TQ_queryCache_3_eventsInOrderUntilQueryBecomesStale (DIFFERS-adjusted: 7 events; the optimistic first result is already `fetching`)
queryCache #4 → test_TQ_queryCache_4_addedEventCarriesTheQuery
queryCache #5 → test_TQ_queryCache_5_addedEventForQueryWithInitialData
queryCache #6 → test_TQ_queryCache_6_listenerCanLimitCacheSize
queryCache #7 → test_TQ_queryCache_7_findByKey
queryCache #8 → test_TQ_queryCache_8_findWithExactFalse
queryCache #11 → test_TQ_queryCache_11_cacheOnErrorAndOnSettledOnError
queryCache #12 → test_TQ_queryCache_12_cacheOnSuccessAndOnSettledOnSuccess
queryClient #9 → test_TQ_queryClient_9_setQueryDefaultsReplacesSameKey
queryClient #10 → test_TQ_queryClient_10_getQueryDefaultsMergesMatchingPrefixes (`gcTime` stands in for the N/A `suspense` option)
queryClient #12 → test_TQ_queryClient_12_defaultQueryOptionsDoesNotDefaultNetworkMode
queryClient #27 → test_TQ_queryClient_27_setQueriesDataUpdatesEveryMatch
queryClient #28 → test_TQ_queryClient_28_setQueriesDataAcceptsFilters
queryClient #29 → test_TQ_queryClient_29_setQueriesDataCreatesNoQuery
queryClient #38 → test_TQ_queryClient_38_ensureQueryDataRevalidatesStaleInBackground
queryClient #45 → test_TQ_queryClient_45_ensureInfiniteQueryDataReturnsCachedData
queryClient #46 → test_TQ_queryClient_46_ensureInfiniteQueryDataFetchesWhenMissing
queryClient #47 → test_TQ_queryClient_47_ensureInfiniteQueryDataRevalidatesStaleInBackground
queryClient #50 → test_TQ_queryClient_50_getQueriesDataReturnsMatches
queryClient #51 → test_TQ_queryClient_51_getQueriesDataEmptyWhenNothingMatches
queryClient #52 → test_TQ_queryClient_52_getQueriesDataAcceptsFilters
queryClient #99 → test_TQ_queryClient_99_prefetchInfiniteQueryStoresFirstPage
queryClient #100 → test_TQ_queryClient_100_prefetchInfiniteQueryLoadsPages
queryClient #101 → test_TQ_queryClient_101_prefetchInfiniteQueryStopsAtNilParam
queryClient #104 → test_TQ_queryClient_104_fetchInfiniteQueryLoadsPages
queryClient #105 → test_TQ_queryClient_105_fetchInfiniteQueryStopsAtNilParam
queryClient #114 → test_TQ_queryClient_114_cancelWithoutRevertKeepsCurrentState (D30: state kept as at cancel time, no CancelledError)
queryClient #144 → test_TQ_queryClient_144_resetSendsUpdatedSetStateEvent
queryClient #159 → test_TQ_queryClient_159_setMutationDefaultsReplacesSameKey
queryClient #160 → test_TQ_queryClient_160_getMutationDefaultsReturnsOnlyMatching
queryObserver #39 → test_TQ_queryObserver_39_functionPropsThatChangedNotify
queryObserver #40 → test_TQ_queryObserver_40_functionPropsThatDidNotChangeDoNotNotify
queryObserver #52 → test_TQ_queryObserver_52_setOptionsSendsOptionsUpdatedEvent
queryObserver #64 → test_TQ_queryObserver_64_fetchOptimisticReturnsResult
queryObserver #65 → test_TQ_queryObserver_65_fetchOptimisticUsesGivenQueryFnAfterQueryRecreated
queryObserver #66 → test_TQ_queryObserver_66_fetchOptimisticResolvesWithDataWrittenDuringFetch
queryObserver #67 → test_TQ_queryObserver_67_errorIsWatchedWithThrowOnError (tracked props given as `notifyOnChangeProps`)
queryObserver #68 → test_TQ_queryObserver_68_errorIsNotWatchedWithoutThrowOnError (tracked props given as `notifyOnChangeProps`)
queryObserver #76 → test_TQ_queryObserver_76_getOptimisticResultFollowsCacheChanges
subscribable #1 → test_TQ_subscribable_1_onSubscribeRunsWhenListenerSubscribes
subscribable #2 → test_TQ_subscribable_2_onSubscribeRunsOncePerSubscribe
subscribable #3 → test_TQ_subscribable_3_onUnsubscribeRunsWhenListenerLeaves
subscribable #4 → test_TQ_subscribable_4_noListenersAtStart
subscribable #5 → test_TQ_subscribable_5_hasListenersWhileSubscribed
subscribable #6 → test_TQ_subscribable_6_noListenersAfterLastLeaves
subscribable #7 → test_TQ_subscribable_7_hasListenersWhileOneRemains

Still skipped after Wave 3: infiniteQueryObserver #1 (D16 infinite select), utils #41–#44, #49, #50 (partial structural sharing), and the Wave 4–6 rows above (QueriesObserver, hydration/persister, initialPromise, streamedQuery).

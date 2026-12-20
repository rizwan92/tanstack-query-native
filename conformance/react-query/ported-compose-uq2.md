# Ported to Compose: useQuery.test.tsx rows 81..160 (RqUseQueryTest2)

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
useQuery #111 → RQ_useQuery_111_hashFunctionCalledOncePerRender (ignored: adapter bug: queryKeyHashFn runs about twice per frame (getOptimisticResult and setOptions each resolve the options))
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

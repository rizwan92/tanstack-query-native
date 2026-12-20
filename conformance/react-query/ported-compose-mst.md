# Ported to Compose: useMutationState, useIsFetching (branch rq-mst)

useMutationState #1 → RQ_useMutationState_1_returnsNumberOfFetchingMutations
useMutationState #2 → RQ_useMutationState_2_updatesWhenClientCleared
useMutationState #3 → RQ_useMutationState_3_filtersByMutationKey
useMutationState #4 → NOT PORTED: CORE row (predicate filter, covered by core tests)
useMutationState #5 → RQ_useMutationState_5_usesProvidedCustomClient
useMutationState #6 → RQ_useMutationState_6_isMutatingUpdatesWhenFiltersChange
useMutationState #7 → RQ_useMutationState_7_updatesWhenFiltersChange
useMutationState #8 → RQ_useMutationState_8_updatesWhenSelectChanges (ignored: adapter bug, new select not re-read without a cache change)
useMutationState #9 → RQ_useMutationState_9_recomputesOnRerenderWithStableInputs (ignored: adapter bug, no re-read on recomposition)
useMutationState #10 → RQ_useMutationState_10_rendersNonShareableSelectResults (ignored: adapter bug, select capturing new state not re-read)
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

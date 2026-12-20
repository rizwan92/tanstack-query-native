# Ported to Compose: useMutation and mutationOptions (ADAPTER rows)

useMutation #1 → RQ_useMutation_1_resetData
useMutation #2 → RQ_useMutation_2_resetError
useMutation #14 → RQ_useMutation_14_failureCountRestartsOnEachMutate
useMutation #30 → RQ_useMutation_30_offlineGoesStraightToPaused
useMutation #32 → RQ_useMutation_32_noStateAfterUnmount
useMutation #40 → RQ_useMutation_40_perCallHooksSkippedAfterUnmount (ignored: adapter bug, per-call mutate hooks still run after rememberMutation left composition)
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

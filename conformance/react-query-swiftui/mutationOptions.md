# mutationOptions.test.tsx

Source: `mutationOptions.test.tsx` @ TanStack Query commit `40991b1`. Total 14 tests: ADAPTER 8, CORE 4, N/A 2, MISSING 0.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | mutationOptions › should return the object received as a parameter without any modification (with mutationKey in mutationOptions) | N/A | - | identity helper for TS inference; MutationOptions is already a value |
| 2 | mutationOptions › should return the object received as a parameter without any modification (without mutationKey in mutationOptions) | N/A | - | identity helper for TS inference; MutationOptions is already a value |
| 3 | mutationOptions › should return the number of fetching mutations when used with useIsMutating (with mutationKey in mutationOptions) | ADAPTER | test_RQ_mutationOptions_3_useIsMutatingCountsOptionsWithMutationKey | shared keyed options; @IsMutating counts 0, 1, 0 |
| 4 | mutationOptions › should return the number of fetching mutations when used with useIsMutating (without mutationKey in mutationOptions) | ADAPTER | test_RQ_mutationOptions_4_useIsMutatingCountsOptionsWithoutMutationKey | shared unkeyed options; @IsMutating counts 0, 1, 0 |
| 5 | mutationOptions › should return the number of fetching mutations when used with useIsMutating | ADAPTER | test_RQ_mutationOptions_5_useIsMutatingCountsTwoOptionsValues | two shared options values; count 0, 2, 0 |
| 6 | mutationOptions › should return the number of fetching mutations when used with useIsMutating (filter mutationOpts1.mutationKey) | ADAPTER | test_RQ_mutationOptions_6_useIsMutatingFilteredByFirstOptionsKey | filter by first options key counts only it |
| 7 | mutationOptions › should return the number of fetching mutations when used with queryClient.isMutating (with mutationKey in mutationOptions) | CORE | test_B32_isFetchingAndIsMutatingAreObservableCounts | client.isMutating() with keyed options |
| 8 | mutationOptions › should return the number of fetching mutations when used with queryClient.isMutating (without mutationKey in mutationOptions) | CORE | test_B32_isFetchingAndIsMutatingAreObservableCounts | client.isMutating() with unkeyed options |
| 9 | mutationOptions › should return the number of fetching mutations when used with queryClient.isMutating | CORE | test_B32_isFetchingAndIsMutatingAreObservableCounts | client.isMutating() with two options values |
| 10 | mutationOptions › should return the number of fetching mutations when used with queryClient.isMutating (filter mutationOpts1.mutationKey) | CORE | test_TQ_mutationCache_9_findAllFiltersCorrectly | isMutating filtered by key counts only matching |
| 11 | mutationOptions › should return the number of fetching mutations when used with useMutationState (with mutationKey in mutationOptions) | ADAPTER | test_RQ_mutationOptions_11_useMutationStateListsOptionsWithMutationKey | @MutationStates lists data of keyed options mutation |
| 12 | mutationOptions › should return the number of fetching mutations when used with useMutationState (without mutationKey in mutationOptions) | ADAPTER | test_RQ_mutationOptions_12_useMutationStateListsOptionsWithoutMutationKey | @MutationStates lists data of unkeyed options mutation |
| 13 | mutationOptions › should return the number of fetching mutations when used with useMutationState | ADAPTER | test_RQ_mutationOptions_13_useMutationStateListsTwoOptionsValues | @MutationStates lists both options values' data |
| 14 | mutationOptions › should return the number of fetching mutations when used with useMutationState (filter mutationOpts1.mutationKey) | ADAPTER | test_RQ_mutationOptions_14_useMutationStateFilteredByFirstOptionsKey | filtered by first options key lists only data1 |

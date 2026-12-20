# mutationOptions.test.tsx

Source: `mutationOptions.test.tsx` @ TanStack Query commit `40991b1`. Total 14 tests: ADAPTER 8, CORE 4, N/A 2, MISSING 0.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | mutationOptions › should return the object received as a parameter without any modification (with mutationKey in mutationOptions) | N/A | - | identity helper for TS inference; MutationOptions is already a reusable value |
| 2 | mutationOptions › should return the object received as a parameter without any modification (without mutationKey in mutationOptions) | N/A | - | identity helper for TS inference; MutationOptions is already a reusable value |
| 3 | mutationOptions › should return the number of fetching mutations when used with useIsMutating (with mutationKey in mutationOptions) | ADAPTER | B32_isFetchingAndIsMutatingAreObservableCounts | shared options value with key; rememberIsMutating counts it |
| 4 | mutationOptions › should return the number of fetching mutations when used with useIsMutating (without mutationKey in mutationOptions) | ADAPTER | B32_isFetchingAndIsMutatingAreObservableCounts | shared options value without key; counted |
| 5 | mutationOptions › should return the number of fetching mutations when used with useIsMutating | ADAPTER | B32_isFetchingAndIsMutatingAreObservableCounts | two shared options values; count 2 then 0 |
| 6 | mutationOptions › should return the number of fetching mutations when used with useIsMutating (filter mutationOpts1.mutationKey) | ADAPTER | B32_isFetchingAndIsMutatingAreObservableCounts | filter by first options' key counts only it |
| 7 | mutationOptions › should return the number of fetching mutations when used with queryClient.isMutating (with mutationKey in mutationOptions) | CORE | B32_isFetchingAndIsMutatingAreObservableCounts | client.isMutating() with keyed options |
| 8 | mutationOptions › should return the number of fetching mutations when used with queryClient.isMutating (without mutationKey in mutationOptions) | CORE | B32_isFetchingAndIsMutatingAreObservableCounts | client.isMutating() with unkeyed options |
| 9 | mutationOptions › should return the number of fetching mutations when used with queryClient.isMutating | CORE | B32_isFetchingAndIsMutatingAreObservableCounts | client.isMutating() with two options values |
| 10 | mutationOptions › should return the number of fetching mutations when used with queryClient.isMutating (filter mutationOpts1.mutationKey) | CORE | TQ_mutationCache_9_findAllFiltersCorrectly | client.isMutating(filter by key) counts only matching |
| 11 | mutationOptions › should return the number of fetching mutations when used with useMutationState (with mutationKey in mutationOptions) | ADAPTER | W3_06_mutationGcTimeAndMutationState | rememberMutationState lists mutation built from shared keyed options |
| 12 | mutationOptions › should return the number of fetching mutations when used with useMutationState (without mutationKey in mutationOptions) | ADAPTER | W3_06_mutationGcTimeAndMutationState | rememberMutationState lists mutation from unkeyed options |
| 13 | mutationOptions › should return the number of fetching mutations when used with useMutationState | ADAPTER | W3_06_mutationGcTimeAndMutationState | rememberMutationState lists both shared options' mutations |
| 14 | mutationOptions › should return the number of fetching mutations when used with useMutationState (filter mutationOpts1.mutationKey) | ADAPTER | W3_06_mutationGcTimeAndMutationState | filtered by first options' key |

# useMutationState.test.tsx

Source: `useMutationState.test.tsx` @ TanStack Query commit `40991b1`. Total 17 tests: ADAPTER 15, CORE 1, N/A 0, MISSING 1.

`useIsMutating` maps to `@IsMutating`, `useMutationState` to `@MutationStates`.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useIsMutating › should return the number of fetching mutations | ADAPTER | test_RQ_useMutationState_1_countsPendingMutations | counts 0, 1, 2, 1, 0 |
| 2 | useIsMutating › should update when the query client is cleared | ADAPTER | test_RQ_useMutationState_2_updatesWhenTheClientIsCleared | client.clear() drops the count to 0 |
| 3 | useIsMutating › should filter correctly by mutationKey | ADAPTER | test_RQ_useMutationState_3_filtersByMutationKey | only the matching mutation is counted |
| 4 | useIsMutating › should filter correctly by predicate | CORE | test_TQ_mutationCache_9_findAllFiltersCorrectly | predicate filter is a core rule |
| 5 | useIsMutating › should use provided custom queryClient | MISSING | explicit `client:` parameter on `@IsMutating` / `@Mutation` | client only from `.queryClient(_:)` |
| 6 | useIsMutating › should update when filters change without a cache update | ADAPTER | test_RQ_useMutationState_6_isMutatingUpdatesWhenFiltersChangeWithoutCacheUpdate | new filters on re-render recount |
| 7 | useMutationState › should update when filters change without a cache update | ADAPTER | test_RQ_useMutationState_7_updatesWhenFiltersChangeWithoutCacheUpdate | new filters re-read; no cache events |
| 8 | useMutationState › should update when select changes without a cache update | ADAPTER | test_RQ_useMutationState_8_updatesWhenSelectChangesWithoutCacheUpdate | new select on re-render re-runs |
| 9 | useMutationState › should recompute %s results on rerender with stable filters and select | ADAPTER | test_RQ_useMutationState_9_recomputesOnRerenderWithStableFiltersAndSelect | Date case; silent meta change replaced by an unannounced value select reads |
| 10 | useMutationState › should render selector results that cannot be structurally shared | ADAPTER | test_RQ_useMutationState_10_rendersSelectorResultsThatChangeWithProps | Date select result follows new props |
| 11 | useMutationState › should update Date selector results when mutation state changes | ADAPTER | test_RQ_useMutationState_11_updatesDateSelectorResultsWhenMutationStateChanges | Date changes when status goes pending to success |
| 12 | useMutationState › should update when only the mutation state changes | ADAPTER | test_RQ_useMutationState_12_updatesWhenOnlyTheMutationStateChanges | statuses [], [pending], [success] |
| 13 | useMutationState › should preserve the result reference with %s inputs | ADAPTER | test_RQ_useMutationState_13_preservesTheResultWithStableAndInlineInputs | both cases; equal result after re-render fires no onChange |
| 14 | useMutationState › should read from a changed custom queryClient | ADAPTER | test_RQ_useMutationState_14_readsFromAChangedClient | client switched via environment; old cache no longer watched |
| 15 | useMutationState › should remove successful mutations when the query client is cleared | ADAPTER | test_RQ_useMutationState_15_removesSuccessfulMutationsWhenTheClientIsCleared | clear() empties the rendered success list |
| 16 | useMutationState › should return variables after calling mutate | ADAPTER | test_RQ_useMutationState_16_returnsVariablesAfterCallingMutate | pending variables [1], then [] with data |
| 17 | useMutationState › should not remove pending variables before the query data written in onSuccess renders | ADAPTER | test_RQ_useMutationState_17_keepsPendingVariablesUntilOnSuccessQueryDataRenders | every body frame shows b as saving or todo |

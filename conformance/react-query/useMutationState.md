# useMutationState.test.tsx

Source: `useMutationState.test.tsx` @ TanStack Query commit `40991b1`. Total 17 tests: ADAPTER 16, CORE 1, N/A 0, MISSING 0.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useIsMutating › should return the number of fetching mutations | ADAPTER | B32_isFetchingAndIsMutatingAreObservableCounts | rememberIsMutating counts 0,1,2,1,0 as two mutations run |
| 2 | useIsMutating › should update when the query client is cleared | ADAPTER | B32_isFetchingAndIsMutatingAreObservableCounts | client.clear() drops rendered count to 0 |
| 3 | useIsMutating › should filter correctly by mutationKey | ADAPTER | B32_isFetchingAndIsMutatingAreObservableCounts | mutationKey filter counts only matching mutation |
| 4 | useIsMutating › should filter correctly by predicate | CORE | TQ_mutationCache_9_findAllFiltersCorrectly | predicate filter is a core filter rule |
| 5 | useIsMutating › should use provided custom queryClient | ADAPTER | - | rememberIsMutating(client = x) without provider |
| 6 | useIsMutating › should update when filters change without a cache update | ADAPTER | - | new filters between recompositions recount without a cache event |
| 7 | useMutationState › should update when filters change without a cache update | ADAPTER | W3_06_mutationGcTimeAndMutationState | new filters between recompositions re-read without a cache event |
| 8 | useMutationState › should update when select changes without a cache update | ADAPTER | W3_06_mutationGcTimeAndMutationState | new select between recompositions re-runs without a cache event |
| 9 | useMutationState › should recompute %s results on rerender with stable filters and select | ADAPTER | W3_06_mutationGcTimeAndMutationState | SwiftUI differs: body re-runs select; Compose skips stable inputs, may miss silent meta change |
| 10 | useMutationState › should render selector results that cannot be structurally shared | ADAPTER | W3_06_mutationGcTimeAndMutationState | non-shareable select result (Date) updates when its input changes |
| 11 | useMutationState › should update Date selector results when mutation state changes | ADAPTER | W3_06_mutationGcTimeAndMutationState | select result changes pending to success; new value shown |
| 12 | useMutationState › should update when only the mutation state changes | ADAPTER | W3_06_mutationGcTimeAndMutationState | status list shows pending then success |
| 13 | useMutationState › should preserve the result reference with %s inputs | ADAPTER | W3_06_mutationGcTimeAndMutationState | inline filters/select lambdas keep same result; no extra emission |
| 14 | useMutationState › should read from a changed custom queryClient | ADAPTER | - | switching client reads new cache and unsubscribes old one |
| 15 | useMutationState › should remove successful mutations when the query client is cleared | ADAPTER | TQ_mutationCache_14_clearNotifiesAfterEveryMutationIsGone | client.clear() empties rendered success list |
| 16 | useMutationState › should return variables after calling mutate | ADAPTER | W3_06_mutationGcTimeAndMutationState | pending variables shown during mutation, gone after |
| 17 | useMutationState › should not remove pending variables before the query data written in onSuccess renders | ADAPTER | W3-12 | no frame lacks item both as pending and as query data |

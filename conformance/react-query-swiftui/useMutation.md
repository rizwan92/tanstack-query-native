# useMutation.test.tsx

Source: `useMutation.test.tsx` @ TanStack Query commit `40991b1`. Total 61 tests: ADAPTER 14, CORE 31, N/A 5, MISSING 11.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useMutation › should be able to reset `data` | ADAPTER | test_RQ_useMutation_1_shouldBeAbleToResetData | reset() returns rendered data to nil (idle) |
| 2 | useMutation › should be able to reset `error` | ADAPTER | test_RQ_useMutation_2_shouldBeAbleToResetError | failed mutation renders error; reset() clears it |
| 3 | useMutation › should call mutate callbacks when useMutation has no callbacks | CORE | test_B38_hookOrderAndContext | per-call mutate hooks run without option hooks |
| 4 | useMutation › should call mutateAsync callbacks when useMutation has no callbacks | MISSING | `core: mutateAsync per-call onSuccess/onError/onSettled` | core mutateAsync takes no per-call hooks |
| 5 | useMutation › should call mutate error callbacks when useMutation has no callbacks | CORE | test_B38_hookOrderAndContext | per-call onError and onSettled run without option hooks |
| 6 | useMutation › should call mutateAsync error callbacks when useMutation has no callbacks | MISSING | `core: mutateAsync per-call onSuccess/onError/onSettled` | core mutateAsync takes no per-call hooks |
| 7 | useMutation › should call only mutate onSuccess when useMutation has no callbacks | CORE | test_B44_perCallCallbacksOnlyForLatestCall | only the given per-call hook runs |
| 8 | useMutation › should call only mutate onError when useMutation has no callbacks | CORE | test_B44_perCallCallbacksOnlyForLatestCall | only the given per-call hook runs |
| 9 | useMutation › should call only mutate onSettled when useMutation has no callbacks | CORE | test_B44_perCallCallbacksOnlyForLatestCall | only the given per-call hook runs |
| 10 | useMutation › should call only mutateAsync onSuccess when useMutation has no callbacks | MISSING | `core: mutateAsync per-call onSuccess/onError/onSettled` | core mutateAsync takes no per-call hooks |
| 11 | useMutation › should call only mutateAsync onError when useMutation has no callbacks | MISSING | `core: mutateAsync per-call onSuccess/onError/onSettled` | core mutateAsync takes no per-call hooks |
| 12 | useMutation › should call only mutateAsync onSettled when useMutation has no callbacks | MISSING | `core: mutateAsync per-call onSuccess/onError/onSettled` | core mutateAsync takes no per-call hooks |
| 13 | useMutation › should be able to call `onSuccess` and `onSettled` after each successful mutate | CORE | test_B44_perCallCallbacksOnlyForLatestCall | option hooks run for every call with its data |
| 14 | useMutation › should set correct values for `failureReason` and `failureCount` on multiple mutate calls | ADAPTER | test_RQ_useMutation_14_shouldSetFailureReasonAndFailureCountOnMultipleMutateCalls | rendered failureCount/failureReason restart on each mutate |
| 15 | useMutation › should be able to call `onError` and `onSettled` after each failed mutate | CORE | test_B44_perCallCallbacksOnlyForLatestCall | option onError and onSettled run for every failed call |
| 16 | useMutation › should be able to call `onSuccess` callback after successful mutate | CORE | test_B38_hookOrderAndContext | option onSuccess then per-call onSuccess |
| 17 | useMutation › should be able to call `onError` callback after failed mutate | CORE | test_B38_hookOrderAndContext | option onError then per-call onError |
| 18 | useMutation › should be able to call `onSettled` callback after mutate | CORE | test_B38_hookOrderAndContext | option onSettled then per-call onSettled |
| 19 | useMutation › should be able to call `onSuccess` callback after successful mutateAsync | MISSING | `core: mutateAsync per-call onSuccess/onError/onSettled` | option then per-call order for mutateAsync |
| 20 | useMutation › should be able to call `onError` callback after failed mutateAsync | MISSING | `core: mutateAsync per-call onSuccess/onError/onSettled` | option then per-call order for mutateAsync |
| 21 | useMutation › should be able to call `onSettled` callback after mutateAsync | MISSING | `core: mutateAsync per-call onSuccess/onError/onSettled` | option then per-call order for mutateAsync |
| 22 | useMutation › should be able to override the useMutation success callbacks | MISSING | `core: mutateAsync per-call onSuccess/onError/onSettled` | uses mutateAsync per-call success hooks |
| 23 | useMutation › should be able to override the error callbacks when using mutateAsync | MISSING | `core: mutateAsync per-call onSuccess/onError/onSettled` | uses mutateAsync per-call error hooks |
| 24 | useMutation › should be able to override the error callbacks when using mutate | CORE | test_B38_hookOrderAndContext | option onError, onSettled then per-call ones |
| 25 | useMutation › should be able to override the settled callbacks when using mutate | CORE | test_B38_hookOrderAndContext | option onSuccess, onSettled then per-call ones |
| 26 | useMutation › should be able to use mutation defaults | CORE | test_B45_mutationDefaultsByKeyPrefix | options with only a key use setMutationDefaults function |
| 27 | useMutation › should be able to retry a failed mutation | CORE | test_TQ_mutation_4_errorStateSequence | retry 1 then success |
| 28 | useMutation › should not retry mutations while offline | CORE | test_B43_offlineMutationWaitsPaused | offline: pending+paused, no run, runs after reconnect |
| 29 | useMutation › should call onMutate even if paused | CORE | test_B43_offlineMutationWaitsPaused | onMutate runs once even while paused offline |
| 30 | useMutation › should optimistically go to paused state if offline | ADAPTER | test_RQ_useMutation_30_shouldOptimisticallyGoToPausedStateIfOffline | no rendered pending+unpaused frame before paused offline |
| 31 | useMutation › should be able to retry a mutation when online | ADAPTER | test_RQ_useMutation_31_shouldBeAbleToRetryAMutationWhenOnline | offlineFirst: first attempt runs, retry waits paused, resumes online |
| 32 | useMutation › should not change state if unmounted | ADAPTER | test_RQ_useMutation_32_shouldNotChangeStateIfUnmounted | unmounted view renders nothing more; cache mutation still succeeds |
| 33 | useMutation › should be able to throw an error when throwOnError is set to true | N/A | - | mutation throwOnError into an error boundary |
| 34 | useMutation › should be able to throw an error when throwOnError is a function that returns true | N/A | - | throwOnError function into an error boundary |
| 35 | useMutation › should not throw an error when throwOnError is set to false | N/A | - | throwOnError false; boundary not involved; error state seen in row 2 |
| 36 | useMutation › should not throw an error when throwOnError is a function that returns false | N/A | - | throwOnError function false; boundary not involved |
| 37 | useMutation › should not throw an error when throwOnError is not set | N/A | - | default no boundary throw; error state seen in row 2 |
| 38 | useMutation › should pass meta to mutation on success | CORE | test_W2_06_metaAndContexts | meta reaches mutation and cache callbacks on success |
| 39 | useMutation › should pass meta to mutation on error | CORE | test_W2_06_metaAndContexts | meta reaches mutation and cache callbacks on error |
| 40 | useMutation › should call cache callbacks when unmounted | ADAPTER | test_RQ_useMutation_40_shouldCallCacheCallbacksWhenUnmounted | after unmount option hooks run, per-call do not; needed adapter fix |
| 41 | useMutation › should call mutate callbacks only for the last observer | CORE | test_B44_perCallCallbacksOnlyForLatestCall | two quick calls: option hooks twice, per-call once for latest |
| 42 | useMutation › should go to error state if onSuccess callback errors | CORE | test_TQ_mutation_26_throwingOnSuccessRunsOnError | throwing onSuccess turns mutation into error |
| 43 | useMutation › should go to error state if onError callback errors | CORE | test_D21_throwingErrorPathHookKeepsMutationError | throwing onError still ends in error state |
| 44 | useMutation › should go to error state if onSettled callback errors | CORE | test_TQ_mutation_28_throwingOnSettledRunsErrorPathAndReportsSecondThrow | throwing onSettled turns mutation into error |
| 45 | useMutation › should use provided custom queryClient | MISSING | explicit `client:` parameter on `@Mutation` | wrappers only read the environment client |
| 46 | useMutation › should be able to chain mutateAsync calls sequentially | ADAPTER | test_RQ_useMutation_46_shouldChainMutateAsyncCallsSequentially | two @Mutation mutateAsync chained in a Task; result rendered |
| 47 | useMutation › should handle error in chained mutateAsync calls | ADAPTER | test_RQ_useMutation_47_shouldHandleErrorInChainedMutateAsyncCalls | chained mutateAsync failure caught; error rendered |
| 48 | useMutation › should set success message from mutate callbacks when mutation succeeds | ADAPTER | test_RQ_useMutation_48_shouldSetSuccessMessageFromMutateCallbacksWhenMutationSucceeds | per-call onSuccess writes observable state shown in view |
| 49 | useMutation › should set error message from mutate callbacks when mutation fails | ADAPTER | test_RQ_useMutation_49_shouldSetErrorMessageFromMutateCallbacksWhenMutationFails | per-call onError writes observable state shown in view |
| 50 | useMutation › should handle conditional error with retry using mutate | ADAPTER | test_RQ_useMutation_50_shouldHandleConditionalErrorWithRetryUsingMutate | mutate again after per-call onError; view shows retry then success |
| 51 | useMutation › should support optimistic update on success | ADAPTER | test_RQ_useMutation_51_shouldSupportOptimisticUpdateOnSuccess | onMutate updates view list at once; success message after |
| 52 | useMutation › should support optimistic update and rollback on error | ADAPTER | test_RQ_useMutation_52_shouldSupportOptimisticUpdateAndRollbackOnError | onMutate removes item from view list; onError restores it |
| 53 | useMutation › should update the cache in onMutate and roll back via onMutateResult in onError | CORE | test_B39_optimisticUpdateAndRollback | onMutate writes cache; onError restores from onMutate result |
| 54 | useMutation › should keep the optimistic update in place when the mutation succeeds | CORE | test_B39_optimisticUpdateAndRollback | optimistic cache write stays after success |
| 55 | useMutation › should be able to run multiple mutateAsync calls in parallel with Promise.all | CORE | test_B41_mutationsAreNotDeduplicated | parallel mutateAsync calls both run |
| 56 | useMutation › should handle Promise.all rejection when one parallel mutateAsync call fails | CORE | test_B41_mutationsAreNotDeduplicated | one parallel mutateAsync failing throws in a task group |
| 57 | useMutation › should handle partial failure in parallel mutateAsync calls with Promise.allSettled | CORE | test_B41_mutationsAreNotDeduplicated | partial failure of parallel mutateAsync calls |
| 58 | useMutation › should pass a non-undefined onMutateResult alongside context to onSuccess | CORE | test_B38_hookOrderAndContext | onMutate result plus function context reach onSuccess |
| 59 | useMutation › should give mutationFn the same QueryClient instance via context | CORE | test_W2_06_metaAndContexts | mutationFn context gives the same client |
| 60 | useMutation › should include mutationKey in the context passed to hook-level callbacks | CORE | test_W2_06_metaAndContexts | hook context carries mutationKey |
| 61 | useMutation › should let onSuccess invalidate queries via context.client without a useQueryClient() closure | CORE | test_W2_06_metaAndContexts | onSuccess invalidates through context client |

# useMutation.test.tsx

Source: `useMutation.test.tsx` @ TanStack Query commit `40991b1`. Total 61 tests: ADAPTER 14, CORE 32, N/A 5, MISSING 10.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useMutation › should be able to reset `data` | ADAPTER | B46 | reset() returns rendered data to null and status idle |
| 2 | useMutation › should be able to reset `error` | ADAPTER | B46 | failed mutation renders error; reset() clears it |
| 3 | useMutation › should call mutate callbacks when useMutation has no callbacks | CORE | B38 | per-call hooks alone run; Compose calls via handle.observer.mutate |
| 4 | useMutation › should call mutateAsync callbacks when useMutation has no callbacks | MISSING | `mutateAsync(variables, onSuccess/onError/onSettled)` (core) | core mutateAsync takes no per-call hooks |
| 5 | useMutation › should call mutate error callbacks when useMutation has no callbacks | CORE | B38 | per-call onError and onSettled run without option hooks |
| 6 | useMutation › should call mutateAsync error callbacks when useMutation has no callbacks | MISSING | `mutateAsync(variables, onSuccess/onError/onSettled)` (core) | core mutateAsync takes no per-call hooks |
| 7 | useMutation › should call only mutate onSuccess when useMutation has no callbacks | CORE | B44 | only the given per-call hook runs |
| 8 | useMutation › should call only mutate onError when useMutation has no callbacks | CORE | B44 | only the given per-call hook runs |
| 9 | useMutation › should call only mutate onSettled when useMutation has no callbacks | CORE | B44 | only the given per-call hook runs |
| 10 | useMutation › should call only mutateAsync onSuccess when useMutation has no callbacks | MISSING | `mutateAsync(variables, onSuccess/onError/onSettled)` (core) | core mutateAsync takes no per-call hooks |
| 11 | useMutation › should call only mutateAsync onError when useMutation has no callbacks | MISSING | `mutateAsync(variables, onSuccess/onError/onSettled)` (core) | core mutateAsync takes no per-call hooks |
| 12 | useMutation › should call only mutateAsync onSettled when useMutation has no callbacks | MISSING | `mutateAsync(variables, onSuccess/onError/onSettled)` (core) | core mutateAsync takes no per-call hooks |
| 13 | useMutation › should be able to call `onSuccess` and `onSettled` after each successful mutate | CORE | B44 | option hooks run for every call with its data |
| 14 | useMutation › should set correct values for `failureReason` and `failureCount` on multiple mutate calls | ADAPTER | TQ_mutation_4_errorStateSequenceWithRetry | rendered failureCount and failureReason restart on each mutate |
| 15 | useMutation › should be able to call `onError` and `onSettled` after each failed mutate | CORE | B44 | option onError and onSettled run for every failed call |
| 16 | useMutation › should be able to call `onSuccess` callback after successful mutate | CORE | B38 | option onSuccess then per-call onSuccess |
| 17 | useMutation › should be able to call `onError` callback after failed mutate | CORE | B38 | option onError then per-call onError |
| 18 | useMutation › should be able to call `onSettled` callback after mutate | CORE | B38 | option onSettled then per-call onSettled |
| 19 | useMutation › should be able to call `onSuccess` callback after successful mutateAsync | MISSING | `mutateAsync(variables, onSuccess/onError/onSettled)` (core) | option then per-call order for mutateAsync |
| 20 | useMutation › should be able to call `onError` callback after failed mutateAsync | MISSING | `mutateAsync(variables, onSuccess/onError/onSettled)` (core) | option then per-call order for mutateAsync |
| 21 | useMutation › should be able to call `onSettled` callback after mutateAsync | MISSING | `mutateAsync(variables, onSuccess/onError/onSettled)` (core) | option then per-call order for mutateAsync |
| 22 | useMutation › should be able to override the useMutation success callbacks | MISSING | `mutateAsync(variables, onSuccess/onError/onSettled)` (core) | uses mutateAsync per-call success hooks |
| 23 | useMutation › should be able to override the error callbacks when using mutateAsync | MISSING | `mutateAsync(variables, onSuccess/onError/onSettled)` (core) | uses mutateAsync per-call error hooks |
| 24 | useMutation › should be able to override the error callbacks when using mutate | CORE | B38 | option onError, onSettled then per-call ones |
| 25 | useMutation › should be able to override the settled callbacks when using mutate | CORE | B38 | option onSuccess, onSettled then per-call ones |
| 26 | useMutation › should be able to use mutation defaults | CORE | B45 | rememberMutation with only a key uses setMutationDefaults function |
| 27 | useMutation › should be able to retry a failed mutation | CORE | TQ_mutation_4_errorStateSequenceWithRetry | retry 1 then success |
| 28 | useMutation › should not retry mutations while offline | CORE | B43 | offline: pending+paused, no run, retries after resume |
| 29 | useMutation › should call onMutate even if paused | CORE | B43 | onMutate runs once even while paused offline |
| 30 | useMutation › should optimistically go to paused state if offline | ADAPTER | B43 | no recomposed pending+unpaused frame before paused offline |
| 31 | useMutation › should be able to retry a mutation when online | CORE | W2_07_offlineFirstRunsTheFirstAttemptOffline | offlineFirst mutation pauses before retry; check mutation case in core |
| 32 | useMutation › should not change state if unmounted | ADAPTER | - | leaving screen mid-mutation: no state delivered after dispose |
| 33 | useMutation › should be able to throw an error when throwOnError is set to true | N/A | - | mutation throwOnError into an error boundary |
| 34 | useMutation › should be able to throw an error when throwOnError is a function that returns true | N/A | - | mutation throwOnError function into an error boundary |
| 35 | useMutation › should not throw an error when throwOnError is set to false | N/A | - | throwOnError false; boundary not involved; error state seen in row 2 |
| 36 | useMutation › should not throw an error when throwOnError is a function that returns false | N/A | - | throwOnError function false; boundary not involved |
| 37 | useMutation › should not throw an error when throwOnError is not set | N/A | - | default no boundary throw; error state seen in row 2 |
| 38 | useMutation › should pass meta to mutation on success | CORE | W2_06_metaOnQueriesMutationsAndContexts | meta reaches mutation and cache callbacks on success |
| 39 | useMutation › should pass meta to mutation on error | CORE | W2_06_metaOnQueriesMutationsAndContexts | meta reaches mutation and cache callbacks on error |
| 40 | useMutation › should call cache callbacks when unmounted | ADAPTER | B44 | after dispose option hooks run, per-call hooks must not; core runs them now |
| 41 | useMutation › should call mutate callbacks only for the last observer | CORE | B44 | two quick calls: option hooks twice, per-call hooks once for latest |
| 42 | useMutation › should go to error state if onSuccess callback errors | CORE | TQ_mutation_26_throwingOptionOnSuccessRunsOnError | throwing onSuccess turns mutation into error |
| 43 | useMutation › should go to error state if onError callback errors | CORE | TQ_mutation_29_throwingErrorPathHooksAreAllReported | throwing onError still ends in error state |
| 44 | useMutation › should go to error state if onSettled callback errors | CORE | TQ_mutation_28_throwingOptionOnSettledRunsOnErrorAndOnSettledAgain | throwing onSettled turns mutation into error |
| 45 | useMutation › should use provided custom queryClient | ADAPTER | - | rememberMutation(client = x) without QueryClientProvider |
| 46 | useMutation › should be able to chain mutateAsync calls sequentially | ADAPTER | B38 | two handles' mutateAsync chained in a UI coroutine scope |
| 47 | useMutation › should handle error in chained mutateAsync calls | ADAPTER | B38 | chained mutateAsync failure caught in UI coroutine, shown in UI |
| 48 | useMutation › should set success message from mutate callbacks when mutation succeeds | ADAPTER | B38 | per-call onSuccess writes Compose state shown on screen |
| 49 | useMutation › should set error message from mutate callbacks when mutation fails | ADAPTER | B38 | per-call onError writes Compose state shown on screen |
| 50 | useMutation › should handle conditional error with retry using mutate | ADAPTER | B44 | mutate again from per-call onError; UI shows retry then success |
| 51 | useMutation › should support optimistic update on success | ADAPTER | B39 | onMutate updates UI list at once; success message shown after |
| 52 | useMutation › should support optimistic update and rollback on error | ADAPTER | B39 | onMutate removes item from UI list; onError restores it |
| 53 | useMutation › should update the cache in onMutate and roll back via onMutateResult in onError | CORE | B39_optimisticUpdateAndRollback | onMutate writes cache; onError restores from context |
| 54 | useMutation › should keep the optimistic update in place when the mutation succeeds | CORE | B39_optimisticUpdateAndRollback | optimistic cache write stays after success |
| 55 | useMutation › should be able to run multiple mutateAsync calls in parallel with Promise.all | CORE | B41_mutationsAreNotDeduplicated | parallel mutateAsync calls both run (awaitAll in Kotlin) |
| 56 | useMutation › should handle Promise.all rejection when one parallel mutateAsync call fails | CORE | B41_mutationsAreNotDeduplicated | one parallel mutateAsync failing makes awaitAll throw |
| 57 | useMutation › should handle partial failure in parallel mutateAsync calls with Promise.allSettled | CORE | B41_mutationsAreNotDeduplicated | partial failure of parallel mutateAsync calls (runCatching per call) |
| 58 | useMutation › should pass a non-undefined onMutateResult alongside context to onSuccess | CORE | B38_hooksRunInOrderWithContext | onMutate result plus function context reach onSuccess |
| 59 | useMutation › should give mutationFn the same QueryClient instance via context | CORE | W2_06_metaOnQueriesMutationsAndContexts | mutationFn context gives the same client |
| 60 | useMutation › should include mutationKey in the context passed to hook-level callbacks | CORE | W2_06_metaOnQueriesMutationsAndContexts | hook context carries mutationKey |
| 61 | useMutation › should let onSuccess invalidate queries via context.client without a useQueryClient() closure | CORE | W2_06_metaOnQueriesMutationsAndContexts | onSuccess invalidates through context client |

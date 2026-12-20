# mutation.test.tsx (34 tests)

Source: `mutation.test.tsx` at TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e. Counts: COVERED 6, PORT 12, FEATURE 8, N/A 5, DIFFERS 3.

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | mutation › should accept null values in mutate | PORT | §7 | mutate(null) passes a null variable through; nullable TVariables on both sides |
| 2 | mutation › should be able to set defaults with setMutationDefaults | COVERED | B45 | TanStack also passes {client, meta, mutationKey} context to fn; we pass variables only |
| 3 | mutation › should set correct success states on mutation | PORT | B38/B46 | Full state sequence idle, pending, pending+context, success; submittedAt set |
| 4 | mutation › should set correct error states on mutation | PORT | B07/§7 | Mutation retry:1 error path: failureCount, failureReason, then error state |
| 5 | mutation › should be able to restore a mutation | FEATURE | persistence (dehydrate/hydrate) | Build mutation from persisted paused state and resume it; §11 |
| 6 | mutation › should not add an existing observer with addObserver | FEATURE | mutationCache.subscribe events | Adding same observer twice emits one observerAdded cache event |
| 7 | mutation › should throw an error from mutate if no mutationFn found | COVERED | B45 | Missing mutationFn fails; ours IllegalStateException on mutateAsync |
| 8 | mutation › should update the mutation state with mutate even without an active subscription 1 | DIFFERS | B44/D05 | TanStack skips per-call callbacks with no subscriber; we always run them |
| 9 | mutation › should update the mutation state with mutate even without an active subscription 2 | DIFFERS | B44/D05 | Duplicate of previous test: callbacks skipped when unsubscribed; state still updates |
| 10 | mutation › should see updated options in mutation callbacks | DIFFERS | §7 | TanStack in-flight mutation uses latest setOptions hooks; we snapshot options at mutate() |
| 11 | mutation › should not continue a retry while the window is not focused | FEATURE | retry pauses while unfocused | Retry waits while app unfocused; resumePausedMutations does not override |
| 12 | mutation › scoped mutations › should run mutations in the same scope in serial | COVERED | B42 | Same scope runs in serial |
| 13 | mutation › scoped mutations › should start the next mutation in the same scope while the window is not focused | PORT | B42 | Next scoped mutation starts while unfocused (networkMode always) |
| 14 | mutation › scoped mutations › should not start the next mutation in the same scope while offline | PORT | B42/B43 | Next scoped mutation stays paused while offline after first finishes |
| 15 | mutation › scoped mutations › should not start the next mutation in the same scope when paused mutations are resumed while the previous one is running | PORT | B42/B43 | resumePausedMutations must not start queued scoped mutation while previous runs |
| 16 | mutation › scoped mutations › should keep a queued mutation paused when its onMutate resolves before its turn | PORT | B42/D05 | Queued scoped mutation stays isPaused when its onMutate finishes early |
| 17 | mutation › should unpause a mutation that goes back online while its onMutate runs | PORT | B43/D05 | Mutation unpauses if network returns while onMutate still running |
| 18 | mutation › should run mutations without scope in parallel | COVERED | B42 | No scope runs in parallel |
| 19 | mutation › should run each scope in parallel, serial within scope | PORT | B42 | Two scopes run in parallel, serial within each scope |
| 20 | mutation › callback return types › should handle all sync callback patterns | N/A | - | JS callback return-type shapes (void/value/Promise); hooks are typed suspend/async |
| 21 | mutation › callback return types › should handle all async callback patterns | COVERED | B40 | Async hooks are awaited in order |
| 22 | mutation › callback return types › should handle Promise.all() and Promise.allSettled() patterns | N/A | - | Promise.all/allSettled return values from hooks; JS-specific |
| 23 | mutation › callback return types › should handle mixed sync/async patterns and return value isolation | N/A | - | Mixed sync/async return values ignored; JS return typing |
| 24 | mutation › callback return types › should handle error cases with all callback patterns | COVERED | B38 | Error path runs onError then onSettled with context |
| 25 | mutation › erroneous mutation callback › should trigger onError callback on error by global onSuccess | FEATURE | MutationCache global callbacks | Global onSuccess throws: option onError still runs, mutation errors |
| 26 | mutation › erroneous mutation callback › should trigger onError callback on error by mutations onSuccess | PORT | D05 | Option onSuccess throws: onError runs, onSettled once, error surfaced |
| 27 | mutation › erroneous mutation callback › should trigger onError callback on error by global onSettled, calling global onSettled callback twice | FEATURE | MutationCache global callbacks | Global onSettled throws; global onSettled called twice, then error surfaced |
| 28 | mutation › erroneous mutation callback › should trigger onError callback on error by mutations onSettled, calling both onSettled callbacks twice | PORT | D05 | Option onSettled throws: onError then onSettled run again, error surfaced |
| 29 | mutation › erroneous mutation callback › should transfer errors by onError and consecutive onSettled callbacks to different execution context where they are reported | FEATURE | MutationCache global callbacks | Hook errors reported separately; ours would replace mutation error (see DIFFERS note) |
| 30 | mutation › should not remove mutation when one observer is removed but another still exists | FEATURE | gcTime for mutations | Mutation stays in cache while any observer remains attached |
| 31 | mutation › should release the retryer once a mutation settles | N/A | - | JS retryer reference release after settle (mutation.continue) |
| 32 | mutation › should release the retryer of a mutation that settled with an error | N/A | - | JS retryer reference release after error settle |
| 33 | mutation › should not re-execute a settled mutation when it is continued | PORT | B43 | resumePausedMutations never re-runs an already finished mutation |
| 34 | mutation › should still continue a restored paused mutation that has no retryer | FEATURE | persistence (dehydrate/hydrate) | Resume restored paused mutation lacking a retryer; §11 |

# mutationCache.test.tsx (18 tests)

Source: `mutationCache.test.tsx` at TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e. Counts: COVERED 0, PORT 1, FEATURE 17, N/A 0, DIFFERS 0.

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | mutationCache › MutationCacheConfig error callbacks › should call onError and onSettled when a mutation errors | FEATURE | MutationCache global callbacks | Cache-level onError/onSettled with mutation arg; onSuccess not called |
| 2 | mutationCache › MutationCacheConfig error callbacks › should be awaited | FEATURE | MutationCache global callbacks | Cache callbacks awaited before option callbacks, in order |
| 3 | mutationCache › MutationCacheConfig success callbacks › should call onSuccess and onSettled when a mutation is successful | FEATURE | MutationCache global callbacks | Cache-level onSuccess/onSettled on success |
| 4 | mutationCache › MutationCacheConfig success callbacks › should be awaited | FEATURE | MutationCache global callbacks | Success cache callbacks awaited before option callbacks |
| 5 | mutationCache › MutationCacheConfig.onMutate › should be called before a mutation executes | FEATURE | MutationCache global callbacks | Cache onMutate called with variables and mutation |
| 6 | mutationCache › MutationCacheConfig.onMutate › should be awaited | FEATURE | MutationCache global callbacks | Cache onMutate awaited before option onMutate |
| 7 | mutationCache › MutationCacheConfig.onMutate › should run options.onMutate synchronously when mutationCache.config.onMutate is not defined | PORT | D05 | Option onMutate runs immediately at mutate(), before any scheduling |
| 8 | mutationCache › find › should filter correctly | FEATURE | mutationCache find/findAll/getAll | find() by exact key, prefix key, predicate |
| 9 | mutationCache › findAll › should filter correctly | FEATURE | mutationCache find/findAll/getAll | findAll() by prefix, predicate, unknown key |
| 10 | mutationCache › garbage collection › should remove unused mutations after gcTime has elapsed | FEATURE | gcTime for mutations | Finished mutation removed after gcTime; callbacks still fire |
| 11 | mutationCache › garbage collection › should not remove mutations if there are active observers | FEATURE | gcTime for mutations | Mutation kept while an observer is subscribed; gc starts after unsubscribe |
| 12 | mutationCache › garbage collection › should be garbage collected later when unsubscribed and mutation is pending | FEATURE | gcTime for mutations | Pending mutation gc waits until it finishes plus gcTime |
| 13 | mutationCache › garbage collection › should call callbacks even with gcTime 0 and mutation still pending | FEATURE | gcTime for mutations | gcTime 0 removes on finish; callbacks still fire |
| 14 | mutationCache › clear › should notify subscribers after all mutations have been removed | FEATURE | mutationCache.subscribe events | clear() emits removed event per mutation |
| 15 | mutationCache › clear › should preserve mutations added by removal subscribers | FEATURE | mutationCache.subscribe events | Mutations added by removal subscribers survive clear() |
| 16 | mutationCache › remove › should remove only the target mutation from scope when multiple scoped mutations exist | FEATURE | gcTime for mutations | remove(mutation) drops only that mutation from its scope |
| 17 | mutationCache › remove › should delete scope when removing the only mutation in that scope | FEATURE | gcTime for mutations | remove() of only scoped mutation deletes the scope |
| 18 | mutationCache › remove › should still notify removal when removing a mutation that does not exist in the cache | FEATURE | mutationCache.subscribe events | remove() of absent mutation still emits removed event |

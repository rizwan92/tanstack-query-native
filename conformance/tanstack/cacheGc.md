# cacheGc.test.tsx — TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e

Tests: 6 | COVERED 0 | PORT 3 | FEATURE 3 | N/A 0 | DIFFERS 0

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | garbage collection after cache removal › should clear an existing mutation timer on clear | FEATURE | mutation gcTime/MutationCache | Mutations have gc timers; ours drop at finish |
| 2 | garbage collection after cache removal › should clear an existing mutation timer on remove | FEATURE | mutation gcTime/MutationCache | Mutation removal clears gc timer |
| 3 | garbage collection after cache removal › should not schedule mutation GC when an observer resets after clear | FEATURE | mutation gcTime/MutationCache | No timer after reset on cleared cache |
| 4 | garbage collection after cache removal › should keep only the replacement query timer when a removed fetch settles | PORT | B29 | clear() mid-fetch, setQueryData, then only new query GC'd |
| 5 | garbage collection after cache removal › should not schedule query GC when an observer unsubscribes after clear | PORT | B14 | Unsubscribe after clear leaves no timer |
| 6 | garbage collection after cache removal › should clear a timer scheduled by an abort listener during removal | PORT | B29 | Unsubscribe inside cancellation during clear leaves no timer |

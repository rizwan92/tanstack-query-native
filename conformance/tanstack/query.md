# query.test.tsx — TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e

Tests: 55 | COVERED 12 | PORT 21 | FEATURE 11 | N/A 6 | DIFFERS 5

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | query › should not let a cancelled retry pause its replacement fetch | PORT | B16 | Cancel during retry delay; replacement runs; skip focus part |
| 2 | query › should collect a cancelled query after its retry delay expires | PORT | D07 | Cancelled during retry, then GC after gcTime |
| 3 | query › should use the longest garbage collection time it has seen | COVERED | D07 | Keeps the largest gcTime |
| 4 | query › should continue retry after focus regain and resolve all promises | FEATURE | retry pauses while unfocused | Retries wait for foreground; ours pauses on network only |
| 5 | query › should continue retry after reconnect and resolve all promises | COVERED | B18 | Retries pause offline, resume online, promise resolves |
| 6 | query › should throw a CancelledError when a paused query is cancelled | PORT | B16 | Cancel while paused (offline): caller gets cancellation error |
| 7 | query › should cancel a paused initial fetch when the last observer unsubscribes | DIFFERS | B15 | TanStack cancels on last unsubscribe; ours finishes it (§11 opt-in) |
| 8 | query › should not throw a CancelledError when fetchQuery is in progress and the last observer unsubscribes when AbortSignal is consumed | DIFFERS | B15 | Relies on cancel-on-unsubscribe with consumed signal |
| 9 | query › should provide context to queryFn | PORT | §4 | Context has queryKey, null pageParam; client/signal not present |
| 10 | query › should continue if cancellation is not supported and signal is not consumed | COVERED | B15 | Fetch finishes after last observer leaves |
| 11 | query › should not continue when last observer unsubscribed if the signal was consumed | DIFFERS | B15 | TanStack cancels if signal used; ours never cancels (§11) |
| 12 | query › should provide an AbortSignal to the queryFn that provides info about the cancellation state | PORT | B16 | Native form: queryFn coroutine/Task cancelled once, no retry |
| 13 | query › should not continue if explicitly cancelled | PORT | B16 | No retries after cancel; fn called once |
| 14 | query › should not error if reset while pending | PORT | B30 | Reset during fetch: no error, idle, caller cancelled |
| 15 | query › should reset to default state when created from hydration | FEATURE | hydration | dehydrate/hydrate then reset |
| 16 | query › should be able to refetch a cancelled query | PORT | B16 | Refetch works after cancel; drop CancelledError-in-state assertion |
| 17 | query › should not have any effect when cancelling a resolved query | PORT | B16 | Cancel after success leaves data |
| 18 | query › should not have any effect when cancelling a rejected query | PORT | B16 | Cancel after error keeps original error |
| 19 | query › should release the retryer once its fetch has settled | FEATURE | QueryCache global onSuccess | Re-fetch from success callback; query.promise internal |
| 20 | query › should keep the previous query status when refetching | PORT | D10 | Status stays error during refetch after error |
| 21 | query › should remove queries with gcTime 0 immediately after unsubscribing | PORT | B14 | gcTime 0 removes on unsubscribe; resubscribe |
| 22 | query › should be garbage collected when unsubscribed to | COVERED | B14 | gcTime 0 removed after unsubscribe |
| 23 | query › should be garbage collected later when unsubscribed and query is fetching | COVERED | D07 | Removal waits for running fetch |
| 24 | query › should not be garbage collected unless there are no subscribers | COVERED | B14 | Kept while observed; gone after |
| 25 | query › should return proper count of observers | PORT | B01 | observerCount tracks subscribe/unsubscribe |
| 26 | query › should store meta object in query | FEATURE | meta | query.meta from options |
| 27 | query › should update meta object on change | FEATURE | meta | meta replaced by later options |
| 28 | query › should use default meta | FEATURE | meta | meta from setQueryDefaults |
| 29 | query › should provide meta object inside query function | FEATURE | meta | meta in QueryFunctionContext |
| 30 | query › should refetch the observer when online method is called | COVERED | B10 | Reconnect refetches active observer |
| 31 | query › should not add an existing observer | PORT | B01 | Subscribe twice counts once |
| 32 | query › should not try to remove an observer that does not exist | PORT | B01 | Unsubscribe without subscribe is harmless |
| 33 | query › should notify remaining observers when one unsubscribes during an update | PORT | B03 | Unsubscribe inside listener; others still notified |
| 34 | query › should not change state on invalidate() if already invalidated | PORT | B27 | Second invalidate emits nothing |
| 35 | query › should not dispatch "fetch" from fetch if query is already fetching | PORT | B02 | Joined fetch emits only fetch and success updates |
| 36 | query › should throw an error from fetch if the queryFn is not defined | COVERED | D09 | Missing queryFn is query error |
| 37 | query › should dispatch an error from fetch if the queryFn returns undefined | N/A | - | T is non-null; undefined return does not exist |
| 38 | query › should not retry on the server | N/A | - | isServer/SSR |
| 39 | query › should use an infinite garbage collection time on the server | N/A | - | isServer/SSR |
| 40 | query › should call initialDataUpdatedAt in constructor if defined as a function | FEATURE | initialData/initialDataUpdatedAt as function | Lambda form evaluated once |
| 41 | query › should work with initialDataUpdatedAt set to zero | PORT | B19 | Zero timestamp kept, not replaced by now |
| 42 | query › should garbage collect queries even if they never fetched | PORT | B14 | setQueryData-only query removed after default gcTime |
| 43 | query › should always revert to idle (#5968) | DIFFERS | B15 | Relies on cancel when last observer leaves; ours completes fetch |
| 44 | query › should not reject a promise when silently cancelled in the background | COVERED | D14 | Caller gets replacing fetch's result |
| 45 | query › should resolve all imperative callers after an invalidation replaces their fetch | COVERED | D14 | All waiters get replacing fetch result |
| 46 | query › should resolve an imperative caller after repeated invalidations replace its fetch | COVERED | D14 | Repeated replacement still resolves caller |
| 47 | query › should have an error log when queryFn data is not serializable | N/A | - | JS structural sharing/JSON; console.error |
| 48 | query › should have an error status when setData has any error inside | FEATURE | structuralSharing option | Throwing user merge fn gives error status (§11) |
| 49 | query › should use persister if provided | FEATURE | persister | Wraps queryFn; result stored as data |
| 50 | query › should use queryFn from observer if not provided in options | N/A | - | Internal Query constructor; defaults path is B23 |
| 51 | query › should log error when queryKey is not an array | N/A | - | JS string keys; QueryKey is typed |
| 52 | query › should call initialData function when it is a function | FEATURE | initialData/initialDataUpdatedAt as function | Lambda form evaluated once |
| 53 | query › should update initialData when Query exists without data | COVERED | D11 | initialData fills fetching query; reset returns to it |
| 54 | query › should not override fetching state when revert happens after new observer subscribes | DIFFERS | B15 | Relies on revert at observer removal |
| 55 | query › should not increment dataUpdateCount when setting initialData on prefetched query | PORT | D11 | dataUpdateCount stays 0; drop isFetchedAfterMount (FEATURE) |

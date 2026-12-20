# mutationObserver.test.tsx (19 tests)

Source: `mutationObserver.test.tsx` at TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e. Counts: COVERED 2, PORT 4, FEATURE 9, N/A 1, DIFFERS 3.

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | mutationObserver › should not remove the current mutation observer on onUnsubscribe if there is still a subscription | N/A | - | StateFlow/Flow collectors are independent; unsubscribing one cannot affect another |
| 2 | mutationObserver › should remove observer on unsubscribe to trigger GC | FEATURE | gcTime for mutations | Unsubscribe lets finished mutation be gc'd after gcTime |
| 3 | mutationObserver › should reattach the observer to the in-flight mutation when resubscribing | PORT | B44/B46 | Observer state keeps tracking in-flight mutation after collector leaves and returns |
| 4 | mutationObserver › should pick up a mutation that settled while unsubscribed when resubscribing | PORT | B44 | Observer shows result of mutation that settled while no collector |
| 5 | mutationObserver › should remove observer on reset to trigger GC | FEATURE | gcTime for mutations | reset() detaches observer so mutation can be gc'd |
| 6 | mutationObserver › should reset the observer when changing mutation keys | DIFFERS | B46/§7 | TanStack resets observer on new mutationKey; our setOptions never resets |
| 7 | mutationObserver › should not affect already existing mutations when changing mutation keys | FEATURE | mutationCache find/findAll/getAll | Existing cached mutation unchanged when observer key changes |
| 8 | mutationObserver › should not affect successful mutations when changing mutation meta | FEATURE | mutation meta | Changing meta leaves a finished successful mutation's meta untouched |
| 9 | mutationObserver › should have different meta in mutation cache when updated between mutations | FEATURE | mutation meta | Meta updated between mutations is stored per mutation |
| 10 | mutationObserver › should not affect rejected mutations when changing mutation meta | FEATURE | mutation meta | Changing meta leaves rejected mutation's meta untouched |
| 11 | mutationObserver › should affect pending mutations when changing mutation meta | FEATURE | mutation meta | Changing meta updates a still pending mutation |
| 12 | mutationObserver › should call mutation callbacks in correct order with correct arguments for success case | COVERED | B38 | Per-call onSuccess/onSettled order and args (TanStack adds context object) |
| 13 | mutationObserver › should call mutation callbacks in correct order with correct arguments for error case | COVERED | B38 | Per-call onError/onSettled order and args |
| 14 | mutationObserver › erroneous mutation callback › should transfer onSuccess and onSettled to different execution context where they are reported | DIFFERS | D05 | TanStack reports per-call hook errors as unhandled rejections; we swallow them |
| 15 | mutationObserver › erroneous mutation callback › should transfer onError and onSettled to different execution context where they are reported | DIFFERS | D05 | Same for onError/onSettled throwing; TanStack surfaces, we ignore |
| 16 | mutationObserver › should not notify cache when setOptions is called with same options | FEATURE | mutationCache.subscribe events | setOptions with identical options emits no observerOptionsUpdated |
| 17 | mutationObserver › should not notify cache on construction, and notify when setOptions changes options | FEATURE | mutationCache.subscribe events | No event on construction; observerOptionsUpdated on changed options |
| 18 | mutationObserver › should not invoke onSettled with the next mutation options when mutate is called inside onSuccess | PORT | B44 | mutate() inside per-call onSuccess: first onSettled still gets first call data |
| 19 | mutationObserver › should not invoke onSettled with the next mutation options when mutate is called inside onError | PORT | B44 | mutate() inside per-call onError: first onSettled keeps its own hook |

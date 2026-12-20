# onlineManager.test.tsx (11 tests)

Source: `onlineManager.test.tsx` at TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e. Counts: COVERED 0, PORT 1, FEATURE 4, N/A 6, DIFFERS 0.

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | onlineManager › should return true from isOnline if navigator is undefined | N/A | - | isOnline true if navigator undefined; JS global |
| 2 | onlineManager › should return true from isOnline if navigator.onLine is true | N/A | - | isOnline reads navigator.onLine; browser |
| 3 | onlineManager › should use online boolean arg in setEventListener | FEATURE | manager setEventListener + first/last-listener hooks | Setup callback receives setOnline; value flows to isOnline |
| 4 | onlineManager › should call previous remove handler when replacing an event listener with setEventListener | FEATURE | manager setEventListener + first/last-listener hooks | Replacing the event listener calls previous cleanup |
| 5 | onlineManager › should not call cleanup (removeEventListener) if window is not defined | N/A | - | No cleanup when window undefined; browser |
| 6 | onlineManager › should not call cleanup (removeEventListener) if window.addEventListener is not defined | N/A | - | No cleanup when window.addEventListener missing; browser |
| 7 | onlineManager › should replace default window listener when a new event listener is set | N/A | - | Replacing default window online/offline listener; browser wiring |
| 8 | onlineManager › should call removeEventListener when last listener unsubscribes | FEATURE | manager setEventListener + first/last-listener hooks | Cleanup runs when last listener unsubscribes |
| 9 | onlineManager › should keep setup function even if last listener unsubscribes | FEATURE | manager setEventListener + first/last-listener hooks | Setup function is kept after last unsubscribe |
| 10 | onlineManager › should update online status from window online and offline events | N/A | - | Window online/offline events; native equivalent belongs in adapter tests |
| 11 | onlineManager › should call listeners when setOnline is called | PORT | §8 | Listeners fire once per change; repeated value ignored |

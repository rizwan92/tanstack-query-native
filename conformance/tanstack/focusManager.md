# focusManager.test.tsx (9 tests)

Source: `focusManager.test.tsx` at TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e. Counts: COVERED 0, PORT 1, FEATURE 4, N/A 4, DIFFERS 0.

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | focusManager › should call previous remove handler when replacing an event listener | FEATURE | manager setEventListener + first/last-listener hooks | Replacing the event listener calls previous cleanup |
| 2 | focusManager › should use focused boolean arg | FEATURE | manager setEventListener + first/last-listener hooks | Setup callback receives setFocused; value flows to isFocused |
| 3 | focusManager › should return true for isFocused if document is undefined | N/A | - | isFocused true when document undefined; JS/browser check |
| 4 | focusManager › should not call cleanup (removeEventListener) if window is not defined | N/A | - | No removeEventListener when window undefined; browser |
| 5 | focusManager › should not call cleanup (removeEventListener) if window.addEventListener is not defined | N/A | - | No cleanup when window.addEventListener missing; browser |
| 6 | focusManager › should replace default window listener when a new event listener is set | N/A | - | Replacing default window visibility listener; browser wiring |
| 7 | focusManager › should call removeEventListener when last listener unsubscribes | FEATURE | manager setEventListener + first/last-listener hooks | Cleanup runs when last listener unsubscribes |
| 8 | focusManager › should keep setup function even if last listener unsubscribes | FEATURE | manager setEventListener + first/last-listener hooks | Setup function is kept after last unsubscribe for next subscriber |
| 9 | focusManager › should call listeners when setFocused is called | PORT | §8/D08 | Listeners fire only on change; repeated same value ignored (undefined reset N/A) |

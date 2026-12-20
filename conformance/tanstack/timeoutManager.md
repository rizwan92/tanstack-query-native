# timeoutManager.test.tsx (5 tests)

Source: `timeoutManager.test.tsx` at TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e. Counts: COVERED 0, PORT 0, FEATURE 0, N/A 4, DIFFERS 1.

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | timeoutManager › TimeoutManager › should proxy calls to globalThis setTimeout/clearTimeout by default | N/A | - | Proxy to JS global setTimeout/setInterval; QueryClock replaces it |
| 2 | timeoutManager › TimeoutManager › setTimeoutProvider › should proxy calls to the configured timeout provider | DIFFERS | §8 | TanStack swaps timeout provider; we inject QueryClock via client constructor |
| 3 | timeoutManager › TimeoutManager › setTimeoutProvider › should warn when switching providers after making call | N/A | - | console.error warning when swapping provider after use; JS |
| 4 | timeoutManager › globalThis timeoutManager instance › should be an instance of TimeoutManager | N/A | - | Global instance type check; JS class |
| 5 | timeoutManager › exported functions › systemSetTimeoutZero › should use globalThis setTimeout with 0 delay | N/A | - | systemSetTimeoutZero uses JS setTimeout(0) |

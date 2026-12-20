# retryer.test.tsx (14 tests)

Source: `retryer.test.tsx` at TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e. Counts: COVERED 4, PORT 3, FEATURE 4, N/A 0, DIFFERS 3.

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | createRetryer › should not pause a cancelled retry after its delay expires ($condition) [it.each: offline, unfocused] | FEATURE | retry pauses while unfocused | Cancelled retry must not pause after delay; offline case ours, unfocused needs feature |
| 2 | createRetryer › should resolve with the result of fn and set status to resolved | COVERED | B05 | Resolves with fn result |
| 3 | createRetryer › should reject after exhausting the retry limit and report each failure | COVERED | B07 | Retry limit exhausted; onFail per attempt with count; rejects with last error |
| 4 | createRetryer › should retry a synchronous throw and resolve once fn succeeds | PORT | B07 | Non-suspending queryFn that throws synchronously is retried |
| 5 | createRetryer › should use the default exponential backoff capped at 30 seconds | PORT | B07 | retry:true infinite and delays 1s,2s,4s,8s,16s,30s cap; no retry:true preset |
| 6 | createRetryer › should reject with a CancelledError carrying the cancel options and call onCancel | DIFFERS | B16 | TanStack CancelledError carries revert/silent options; we always revert, never error |
| 7 | createRetryer › should ignore cancel after the retryer resolved | PORT | B16 | Cancel after completion is a no-op; data and status unchanged |
| 8 | createRetryer › should reject the pending retry instead of re-running when cancelRetry was called | DIFFERS | B15 | TanStack cancelRetry stops pending retry when last observer leaves; we keep retrying |
| 9 | createRetryer › should resume retrying after continueRetry reverts cancelRetry | DIFFERS | B15 | continueRetry re-enables retry after cancelRetry; no equivalent in ours |
| 10 | createRetryer › should pause when offline during a retry and continue when back online | COVERED | B18 | Retry pauses offline and continues on reconnect |
| 11 | createRetryer › should run even when offline with networkMode "always" | COVERED | B18 | networkMode always runs while offline |
| 12 | createRetryer › should start offline with networkMode "offlineFirst" but pause when the retry stays offline | FEATURE | networkMode offlineFirst | offlineFirst: first run offline, pause when retry stays offline |
| 13 | createRetryer › should reflect network availability in canFetch and canStart | FEATURE | networkMode offlineFirst | canFetch/canStart by mode incl. offlineFirst |
| 14 | createRetryer › should reuse the initialPromise on the first run and call fn only on retries | FEATURE | initialPromise | First run reuses supplied promise; fn only on retries |

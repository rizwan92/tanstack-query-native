# notifyManager.test.tsx (8 tests)

Source: `notifyManager.test.tsx` at TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e. Counts: COVERED 0, PORT 0, FEATURE 6, N/A 2, DIFFERS 0.

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | notifyManager › should use default notifyFn | FEATURE | notifyManager batching | schedule() runs callback via default scheduler |
| 2 | notifyManager › should use default batchNotifyFn | FEATURE | notifyManager batching | Nested batch/schedule runs each callback once, flushed after outer batch |
| 3 | notifyManager › should use a custom scheduler when configured | FEATURE | notifyManager batching | Custom scheduler decides when queued callbacks flush |
| 4 | notifyManager › should notify if error is thrown | FEATURE | notifyManager batching | Queued callbacks still flushed if batch body throws |
| 5 | notifyManager › should use custom batch notify function | FEATURE | notifyManager batching | Custom batch-notify function wraps the flush (e.g. main-thread dispatch) |
| 6 | notifyManager › should batch calls correctly | FEATURE | notifyManager batching | batchCalls wraps a function so calls are scheduled |
| 7 | subscribeToSnapshot › should notify once per notify manager flush and follow the configured scheduler | N/A | - | React useSyncExternalStore subscribeToSnapshot adapter |
| 8 | subscribeToSnapshot › should notify in the same batch as earlier notify manager callbacks, in order | N/A | - | React snapshot subscription batching order |

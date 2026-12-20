# removable.test.tsx — TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e

Tests: 12 | COVERED 4 | PORT 5 | FEATURE 0 | N/A 3 | DIFFERS 0

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | updateGcTime › should default to 5 minutes when no gcTime is provided on the client | PORT | §4 | Default gcTime 5 min on query |
| 2 | updateGcTime › should use the provided gcTime when it is larger than the default | COVERED | D07 | Larger gcTime kept |
| 3 | updateGcTime › should use an explicit gcTime even when it is smaller than the default | PORT | D07 | Explicit smaller gcTime used on fresh query |
| 4 | updateGcTime › should never decrease an already larger gcTime | COVERED | D07 | Largest gcTime wins |
| 5 | updateGcTime › should default to Infinity on the server | N/A | - | isServer/SSR |
| 6 | scheduleGc › should schedule optionalRemove after a valid gcTime | COVERED | B14 | Removed after gcTime |
| 7 | scheduleGc › should not schedule when gcTime is not a valid timeout | PORT | §4 | Infinite gcTime: never removed |
| 8 | scheduleGc › should clear a previously scheduled timeout before scheduling a new one | PORT | B14 | Repeated unsubscribe reschedules, one removal |
| 9 | clearGcTimeout › should clear a scheduled timeout | COVERED | B14 | New observer cancels pending removal |
| 10 | clearGcTimeout › should do nothing when no timeout is scheduled | N/A | - | Internal timer API on protected Removable |
| 11 | clearGcTimeout › should not clear the same timeout twice | N/A | - | Internal timer API on protected Removable |
| 12 | destroy › should clear the scheduled gc timeout | PORT | B29 | Removed query's gc job never fires |

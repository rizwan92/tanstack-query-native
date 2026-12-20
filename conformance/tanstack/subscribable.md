# subscribable.test.tsx (9 tests)

Source: `subscribable.test.tsx` at TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e. Counts: COVERED 0, PORT 0, FEATURE 7, N/A 1, DIFFERS 1.

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | Subscribable › should call onSubscribe when a listener subscribes | FEATURE | manager setEventListener + first/last-listener hooks | onSubscribe hook fires when a listener subscribes |
| 2 | Subscribable › should call onSubscribe once per subscribe call | FEATURE | manager setEventListener + first/last-listener hooks | onSubscribe hook fires once per subscribe call |
| 3 | Subscribable › should call onUnsubscribe when a listener unsubscribes | FEATURE | manager setEventListener + first/last-listener hooks | onUnsubscribe hook fires when a listener unsubscribes |
| 4 | Subscribable › should return `false` from hasListeners when there are no listeners | FEATURE | manager setEventListener + first/last-listener hooks | hasListeners false with no listeners; no such query on BooleanSignal |
| 5 | Subscribable › should return `true` from hasListeners while a listener is subscribed | FEATURE | manager setEventListener + first/last-listener hooks | hasListeners true while subscribed |
| 6 | Subscribable › should return `false` from hasListeners after the last listener unsubscribes | FEATURE | manager setEventListener + first/last-listener hooks | hasListeners false after last unsubscribe |
| 7 | Subscribable › should still have listeners while at least one remains subscribed | FEATURE | manager setEventListener + first/last-listener hooks | hasListeners stays true while another listener remains |
| 8 | Subscribable › should deduplicate the same listener reference | DIFFERS | §8 | TanStack Set dedupes same listener; our list registers it twice |
| 9 | Subscribable › should keep a stable subscribe reference when destructured | N/A | - | Destructured subscribe keeps JS this binding |

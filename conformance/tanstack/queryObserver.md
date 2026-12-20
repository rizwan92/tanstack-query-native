# queryObserver.test.tsx

Source: `queryObserver.test.tsx` @ TanStack Query commit `40991b1632e48d50b43c0016fdf4253bd78bc62e`. Total 79 tests: COVERED 12, PORT 18, FEATURE 39, N/A 6, DIFFERS 4.

| # | describe › test title | Class | Ref | Note (≤15 words) |
|---|---|---|---|---|
| 1 | queryObserver › should select again when an input that threw comes back | FEATURE | select error handling | select that throws becomes result error; ours would crash |
| 2 | queryObserver › should trigger a fetch when subscribed | COVERED | B05 | first subscribe triggers exactly one fetch |
| 3 | queryObserver › should go through a pending state even when the queryFn returns synchronously | PORT | B05 | instantly-returning queryFn still emits pending+fetching first |
| 4 | queryObserver › should be able to read latest data after subscribing | PORT | B25 | setQueryData then disabled observer shows success data |
| 5 | queryObserver › enabled is a callback that initially returns false › should not fetch on mount | COVERED | B11 | disabled observer does not fetch on mount (boolean form) |
| 6 | queryObserver › enabled is a callback that initially returns false › should not be re-fetched when invalidated with refetchType: all | PORT | B27 | invalidate with refetchType all must not fetch a disabled query |
| 7 | queryObserver › enabled is a callback that initially returns false › should still trigger a fetch when refetch is called | COVERED | B11 | refetch() fetches although disabled |
| 8 | queryObserver › enabled is a callback that initially returns false › should fetch if unsubscribed, then enabled returns true, and then re-subscribed | PORT | B09 | enable via setOptions while unsubscribed; resubscribe fetches |
| 9 | queryObserver › enabled is a callback that initially returns false › should not be re-fetched if not subscribed to after enabled was toggled to true (fetchStatus: "idle") | FEATURE | enabled as callback | callback flips true after unsubscribe; invalidate must not refetch |
| 10 | queryObserver › enabled is a callback that initially returns false › should not be re-fetched if not subscribed to after enabled was toggled to true (fetchStatus: "fetching") | FEATURE | enabled as callback | callback flips true while observed; invalidate refetches active |
| 11 | queryObserver › enabled is a callback that initially returns false › should handle that the enabled callback updates the return value | FEATURE | enabled as callback | refetchType inactive/active follows live callback value |
| 12 | queryObserver › should be able to read latest data when re-subscribing (but not re-fetching) | PORT | B09 | resubscribe after completed fetch shows data, no refetch at staleTime Infinite |
| 13 | queryObserver › should notify when switching query | PORT | B22 | emission sequence pending,success,pending,success across key switch |
| 14 | queryObserver › should be able to fetch with a selector | COVERED | B21 | select applied to fetched data |
| 15 | queryObserver › should be able to fetch with a selector using the fetch method | PORT | B21 | refetchAsync result carries the selected data |
| 16 | queryObserver › should be able to fetch with a selector and object syntax | COVERED | B21 | duplicate of selector fetch test |
| 17 | queryObserver › should run the selector again if the data changed | PORT | B21 | refetch with new data gives new selected value; skip call count |
| 18 | queryObserver › should run the selector again if the selector changed | PORT | B21 | swapping select re-emits mapped data; skip call counts |
| 19 | queryObserver › should not run the selector again if the data and selector did not change | FEATURE | select memoization | select must not rerun when data and selector unchanged (call count) |
| 20 | queryObserver › should not run the selector again if the data did not change | FEATURE | select memoization | select must not rerun when refetched data is equal |
| 21 | queryObserver › should keep the result stable when updating a cached selector error | FEATURE | select error handling | cached select error keeps result instance stable |
| 22 | queryObserver › should always run the selector again if selector throws an error and selector is not referentially stable | FEATURE | select error handling | throwing select re-runs on each refetch, status error |
| 23 | queryObserver › should not have isPlaceholderData true when selector throws on placeholder data | FEATURE | select error handling | placeholder not flagged when select throws |
| 24 | queryObserver › should return stale data if selector throws an error | FEATURE | select error handling | select error keeps previously selected data, sets error |
| 25 | queryObserver › should not leak the select error of the previous query into the result of a different query | FEATURE | select error handling | select error must not leak into a different query |
| 26 | queryObserver › should not leak a stale select error through the memoized placeholderData path | FEATURE | select error handling | select error must not leak through placeholder path |
| 27 | queryObserver › should clear the select error when the query is reset | FEATURE | select error handling | resetQueries clears the select error |
| 28 | queryObserver › should structurally share the selector | N/A | - | JS object-reference identity of structurally shared select output; B04 equality covers |
| 29 | queryObserver › should not trigger a fetch when subscribed and disabled | COVERED | B11 | disabled observer never fetches on subscribe |
| 30 | queryObserver › should not trigger a fetch when subscribed and disabled by callback | FEATURE | enabled as callback | enabled given as function returning false |
| 31 | queryObserver › should not trigger a fetch when not subscribed | PORT | B11 | constructing an observer without subscribing never fetches |
| 32 | queryObserver › should be able to watch a query without defining a query function | PORT | D09 | observer without queryFn tracks cache; later fetchQuery notifies it |
| 33 | queryObserver › should accept unresolved query config in update function | PORT | B03 | setOptions on disabled observer; external fetch emits success |
| 34 | queryObserver › should be able to handle multiple subscribers | COVERED | B01 | each Flow collector is its own observer; both get updates |
| 35 | queryObserver › should stop retry when unsubscribing | DIFFERS | B15 | TanStack stops pending retries when last observer leaves; ours keeps going |
| 36 | queryObserver › should clear interval when unsubscribing to a refetchInterval query | COVERED | B12 | interval stops when unsubscribed; gc covered by B14 |
| 37 | queryObserver › should refetch at the interval returned when refetchInterval is a function | FEATURE | refetchInterval as function | interval returned by a function |
| 38 | queryObserver › should call refetchInterval with the query when it is a function | FEATURE | refetchInterval as function | function receives the query |
| 39 | queryObserver › should notify listeners when notifyOnChangeProps is a function returning props that changed | FEATURE | notifyOnChangeProps | function returns props to watch; changed prop notifies |
| 40 | queryObserver › should not notify listeners when notifyOnChangeProps is a function returning props that did not change | FEATURE | notifyOnChangeProps | watched prop unchanged means no notification |
| 41 | queryObserver › should use placeholderData as non-cache data when pending a query with no data | COVERED | B20 | placeholder shown as success, then real data (D17) |
| 42 | queryObserver › should structurally share placeholder data | N/A | - | JS reference identity of placeholder object |
| 43 | queryObserver › should throw an error if enabled option type is not valid | N/A | - | JS runtime type check of enabled option; Kotlin/Swift types forbid it |
| 44 | queryObserver › should return the current query from getCurrentQuery | PORT | B22 | observer exposes its current query/key |
| 45 | queryObserver › should throw an error if throwOnError option is true | FEATURE | throwOnError | refetch(throwOnError) rethrows; ours returns error in result |
| 46 | queryObserver › should not refetch in background if refetchIntervalInBackground is false | PORT | D06 | no polling while unfocused; implemented but untested |
| 47 | queryObserver › should not use replaceEqualDeep for select value when structuralSharing option is true | N/A | - | JS structuralSharing flag and reference identity |
| 48 | queryObserver › should not use replaceEqualDeep for select value when structuralSharing option is true and placeholderData is defined | N/A | - | JS structuralSharing flag and reference identity |
| 49 | queryObserver › should pass the correct previous queryKey (from prevQuery) to placeholderData function params with select | FEATURE | placeholderData previous-query arg | placeholder function also gets previous query/key |
| 50 | queryObserver › should pass the correct previous data to placeholderData function params when select function is used in conjunction | PORT | B20 | keep-previous placeholder works together with select |
| 51 | queryObserver › should use cached selectResult when switching between queries and placeholderData returns previousData | FEATURE | select memoization | stable select reused when keys switch; call count |
| 52 | queryObserver › should notify cache listeners when setOptions is called | FEATURE | QueryCache event subscription | observerOptionsUpdated cache event on setOptions |
| 53 | queryObserver › should not be stale for disabled observers | DIFFERS | B08 | TanStack: disabled observer never stale; ours reports stale with no data |
| 54 | queryObserver › should not schedule timers for disabled observers | PORT | B12 | disabled observer schedules no stale timer/interval; our stale timer ignores enabled |
| 55 | queryObserver › should not schedule timers on the server | N/A | - | isServer/SSR timer suppression |
| 56 | queryObserver › should allow staleTime as a function | FEATURE | staleTime as function | staleTime computed from the query |
| 57 | queryObserver › should not see queries as stale is staleTime is Static | FEATURE | staleTime static | staleTime static: never stale, even when invalidated |
| 58 | queryObserver › should return true from shouldFetchOnWindowFocus when refetchOnWindowFocus is true | COVERED | B10 | refetchOnFocus true refetches stale data |
| 59 | queryObserver › should return false from shouldFetchOnWindowFocus when refetchOnWindowFocus is false | COVERED | B10 | refetchOnFocus false never refetches |
| 60 | queryObserver › should return true from shouldFetchOnWindowFocus when refetchOnWindowFocus is "always" even if the query is fresh | COVERED | B10 | always refetches even when fresh (mode rule of B09) |
| 61 | queryObserver › should return true from shouldFetchOnWindowFocus when refetchOnWindowFocus is a function returning true | FEATURE | refetchOn* as function | refetchOnFocus function returns true; receives query |
| 62 | queryObserver › should return false from shouldFetchOnWindowFocus when refetchOnWindowFocus is a function returning false | FEATURE | refetchOn* as function | refetchOnFocus function returns false |
| 63 | queryObserver › should return true from shouldFetchOnWindowFocus when refetchOnWindowFocus is a function returning "always" even if the query is fresh | FEATURE | refetchOn* as function | refetchOnFocus function returns always |
| 64 | queryObserver › should fetch and return optimistic result via fetchOptimistic | FEATURE | fetchOptimistic | suspense-style await returning first result |
| 65 | queryObserver › should use the supplied queryFn via fetchOptimistic after the query is recreated | FEATURE | fetchOptimistic | uses supplied queryFn after query was recreated |
| 66 | queryObserver › should resolve fetchOptimistic with cached data while the fetch continues | FEATURE | fetchOptimistic | resolves with cached data while fetch continues |
| 67 | queryObserver › should track error prop when throwOnError is true | FEATURE | throwOnError, notifyOnChangeProps | tracked props include error when throwOnError set |
| 68 | queryObserver › should not track error prop when throwOnError is not set | FEATURE | throwOnError, notifyOnChangeProps | error not tracked unless throwOnError; listener skipped |
| 69 | queryObserver › should not refetch on mount when retryOnMount is false and query is in error state | FEATURE | retryOnMount | retryOnMount false: errored query not refetched on mount |
| 70 | queryObserver › should not refetchOnMount when set to "always" when staleTime is Static | FEATURE | staleTime static | static staleTime blocks refetchOnMount always |
| 71 | queryObserver › should not refetchOnWindowFocus when staleTime is static and query has background error | FEATURE | staleTime static | static staleTime blocks focus refetch after background error |
| 72 | queryObserver › should refetchOnWindowFocus when query has background error and staleTime is not static | DIFFERS | B08 | TanStack: failed background refetch makes data stale, focus refetches; ours stays fresh |
| 73 | queryObserver › should set fetchStatus to idle when _optimisticResults is isRestoring | FEATURE | isRestoring | fetch held idle while persisted cache restores |
| 74 | queryObserver › should return isEnabled depending on enabled being resolved | FEATURE | enabled as callback, isEnabled result flag | isEnabled reflects enabled callback result |
| 75 | queryObserver › should return isEnabled as true per default | FEATURE | isEnabled result flag | result.isEnabled true by default |
| 76 | queryObserver › should update currentResult when getOptimisticResult is called with changed data | FEATURE | getOptimisticResult | render-time result recomputed from cache changes |
| 77 | queryObserver › StrictMode behavior › should deduplicate calls to queryFn | PORT | B15 | unsubscribe then resubscribe mid-fetch yields one queryFn call |
| 78 | queryObserver › StrictMode behavior › should resolve with data when signal was consumed | DIFFERS | B15 | TanStack cancels on unsubscribe if signal consumed, refetches on resubscribe; ours never cancels |
| 79 | queryObserver › should keep a placeholder that select maps to undefined | PORT | B20 | placeholder kept when select maps to null; new placeholder fn returning null means pending |

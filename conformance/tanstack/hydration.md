# hydration.test.tsx

Source: `hydration.test.tsx` @ TanStack Query commit `40991b1632e48d50b43c0016fdf4253bd78bc62e`. Total 46 tests: COVERED 0, PORT 0, FEATURE 30, N/A 16, DIFFERS 0.

| # | describe › test title | Class | Ref | Note (≤15 words) |
|---|---|---|---|---|
| 1 | dehydration and rehydration › dehydrateQuery › should dehydrate a query directly without optional callbacks | FEATURE | hydration | dehydrateQuery snapshot with dehydratedAt, state copy |
| 2 | dehydration and rehydration › dehydrateQuery › should serialize data when dehydrating a query directly | FEATURE | hydration, hydration/serializeData | serializeData hook on dehydrate |
| 3 | dehydration and rehydration › dehydrateQuery › should use shouldRedactErrors when dehydrating a query directly | N/A | - | SSR streaming promise error redaction |
| 4 | dehydration and rehydration › should work with serializable values | FEATURE | hydration | round-trip plain values through JSON |
| 5 | dehydration and rehydration › should not dehydrate queries if dehydrateQueries is set to false | FEATURE | hydration | shouldDehydrateQuery false excludes queries |
| 6 | dehydration and rehydration › should use the garbage collection time from the client | FEATURE | hydration | hydrated query is collected by new client gcTime |
| 7 | dehydration and rehydration › should be able to provide default options for the hydrated queries | FEATURE | hydration | hydrate(defaultOptions) applied to hydrated queries |
| 8 | dehydration and rehydration › should respect query defaultOptions specified on the QueryClient | FEATURE | hydration | client-level hydrate/dehydrate default options |
| 9 | dehydration and rehydration › should respect mutation defaultOptions specified on the QueryClient | FEATURE | hydration, hydration/mutations | client-level mutation dehydrate options |
| 10 | dehydration and rehydration › should work with complex keys | FEATURE | hydration | complex keys survive JSON round-trip |
| 11 | dehydration and rehydration › should only hydrate successful queries by default | FEATURE | hydration | only successful queries dehydrate by default |
| 12 | dehydration and rehydration › should filter queries via dehydrateQuery | FEATURE | hydration | shouldDehydrateQuery filter |
| 13 | dehydration and rehydration › should not overwrite query in cache if hydrated query is older | FEATURE | hydration | older hydrated data does not overwrite newer cache |
| 14 | dehydration and rehydration › should overwrite query in cache if hydrated query is newer | FEATURE | hydration | newer hydrated data overwrites cache |
| 15 | dehydration and rehydration › should be able to dehydrate mutations and continue on hydration | FEATURE | hydration, hydration/mutations | paused mutation persisted, resumes after hydrate |
| 16 | dehydration and rehydration › should not dehydrate mutations if dehydrateMutations is set to false | FEATURE | hydration, hydration/mutations | dehydrateMutations false skips mutations |
| 17 | dehydration and rehydration › should not dehydrate mutation if mutation state is set to pause | FEATURE | hydration, hydration/mutations | default skips non-paused mutations (state filter) |
| 18 | dehydration and rehydration › should support hydratedState with undefined queries and mutations | FEATURE | hydration | tolerate missing queries/mutations arrays |
| 19 | dehydration and rehydration › should set the fetchStatus to idle when creating a query with dehydrate | FEATURE | hydration | in-flight query hydrates as idle |
| 20 | dehydration and rehydration › should dehydrate and hydrate meta for queries | FEATURE | hydration, meta | query meta round-trip |
| 21 | dehydration and rehydration › should dehydrate and hydrate meta for mutations | FEATURE | hydration, hydration/mutations, meta | mutation meta round-trip |
| 22 | dehydration and rehydration › should not change fetchStatus when updating a query with dehydrate | FEATURE | hydration | hydrating into existing query keeps its fetchStatus |
| 23 | dehydration and rehydration › should dehydrate and hydrate mutation scopes | FEATURE | hydration, hydration/mutations | mutation scope id round-trip |
| 24 | dehydration and rehydration › should dehydrate promises for pending queries | N/A | - | SSR streaming of pending-query promise |
| 25 | dehydration and rehydration › should hydrate promises even without observers | N/A | - | SSR streaming promise hydrated without observers |
| 26 | dehydration and rehydration › should transform promise result | N/A | - | SSR streaming promise result transform |
| 27 | dehydration and rehydration › should transform query data if promise is already resolved | FEATURE | hydration, hydration/serializeData | serialize/deserialize data for already-resolved query |
| 28 | dehydration and rehydration › should overwrite query in cache if hydrated query is newer (with transformation) | FEATURE | hydration, hydration/serializeData | newer hydrated data overwrites, with deserializeData |
| 29 | dehydration and rehydration › should overwrite query in cache if hydrated query is newer (with promise) | N/A | - | SSR streaming promise overwrite rule |
| 30 | dehydration and rehydration › should not overwrite query in cache if existing query is newer (with promise) | N/A | - | SSR streaming promise overwrite rule |
| 31 | dehydration and rehydration › should overwrite data when a new promise is streamed in | N/A | - | SSR streaming of re-sent promise |
| 32 | dehydration and rehydration › should not redact errors when shouldRedactErrors returns false | N/A | - | SSR promise error redaction |
| 33 | dehydration and rehydration › should redact errors by default when shouldRedactErrors is not set | N/A | - | SSR promise error redaction (default) |
| 34 | dehydration and rehydration › should log error in development environment when redacting errors | N/A | - | dev-environment console logging of redaction |
| 35 | dehydration and rehydration › should rehydrate synchronous thenable immediately | N/A | - | JS synchronous thenable from SSR stream |
| 36 | dehydration and rehydration › should preserve queryType for infinite queries during hydration | FEATURE | hydration, hydration/infinite | infinite query type preserved by hydration |
| 37 | dehydration and rehydration › should attach infiniteQueryBehavior during hydration | FEATURE | hydration, hydration/infinite | infinite behaviour attached on hydrate |
| 38 | dehydration and rehydration › should restore infinite query type through dehydrate and hydrate cycle | FEATURE | hydration, hydration/infinite | infinite type survives dehydrate-hydrate cycle |
| 39 | dehydration and rehydration › should preserve pages structure when refetching infinite query after hydration | FEATURE | hydration, hydration/infinite | pages structure kept when refetching after hydrate |
| 40 | dehydration and rehydration › should retain infinite query type after subsequent setOptions calls | FEATURE | hydration, hydration/infinite | infinite type kept after setOptions |
| 41 | dehydration and rehydration › should restore all pages when refetching multi-page infinite query after hydration | FEATURE | hydration, hydration/infinite | refetch restores all pages after hydrate |
| 42 | dehydration and rehydration › should set status to success when rehydrating an existing pending query with a synchronously resolved promise | N/A | - | SSR streaming promise resolved into pending query |
| 43 | dehydration and rehydration › should not transition to a fetching/pending state when hydrating an already resolved promise into a new query | N/A | - | SSR streaming promise into new query |
| 44 | dehydration and rehydration › should not transition to a fetching/pending state when hydrating an already resolved promise into an existing query | N/A | - | SSR streaming promise into existing query |
| 45 | dehydration and rehydration › should set dataUpdatedAt when hydrating a resolved streamed query into a new cache entry | N/A | - | SSR streaming promise dataUpdatedAt, new entry |
| 46 | dehydration and rehydration › should set dataUpdatedAt when hydrating a resolved streamed query into an existing cache entry | N/A | - | SSR streaming promise dataUpdatedAt, existing entry |

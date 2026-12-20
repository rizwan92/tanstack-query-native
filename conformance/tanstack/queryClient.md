# queryClient.test.tsx — TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e

Tests: 160 | COVERED 40 | PORT 42 | FEATURE 65 | N/A 8 | DIFFERS 5

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | defaultOptions › should merge defaultOptions | PORT | B23 | Client-level default queryFn used when call has none |
| 2 | defaultOptions › should merge defaultOptions when query is added to cache | COVERED | B23 | Client defaults incl. gcTime reach the query |
| 3 | defaultOptions › should get defaultOptions | PORT | - | Trivial accessor for client defaultOptions |
| 4 | setQueryDefaults › should not trigger a fetch | PORT | B23 | Setting defaults creates no query, fetches nothing |
| 5 | setQueryDefaults › should be able to override defaults | COVERED | B23 | Default queryFn used by observer refetch |
| 6 | setQueryDefaults › should match the query key partially | COVERED | B23 | Prefix key defaults apply to longer keys |
| 7 | setQueryDefaults › should not match if the query key is a subset | PORT | B23 | Defaults for longer key must not apply to shorter key |
| 8 | setQueryDefaults › should also set defaults for observers | PORT | B23 | Default enabled=false respected by observer |
| 9 | setQueryDefaults › should update existing query defaults | FEATURE | getQueryDefaults | Needs getter; second set replaces first for same key |
| 10 | setQueryDefaults › should merge defaultOptions | FEATURE | getQueryDefaults | getQueryDefaults merges all matching prefixes (suspense part N/A) |
| 11 | defaultQueryOptions › should default networkMode when persister is present | FEATURE | persister, networkMode offlineFirst | Persister implies offlineFirst default |
| 12 | defaultQueryOptions › should not default networkMode without persister | FEATURE | defaultQueryOptions getter | Public resolved-options accessor missing |
| 13 | defaultQueryOptions › should not default networkMode when already present | FEATURE | persister, networkMode offlineFirst | Explicit networkMode wins over persister default |
| 14 | setQueryData › should not crash if query could not be found | COVERED | B25 | Updater gets null for missing query |
| 15 | setQueryData › should not crash when variable is null | PORT | B25 | Key with null part; set twice |
| 16 | setQueryData › should use default options | FEATURE | queryKeyHashFn | Custom key hash from default options |
| 17 | setQueryData › should create a new query if query was not found 1 | COVERED | B25 | Creates query when missing |
| 18 | setQueryData › should create a new query if query was not found 2 | COVERED | B25 | Creates query when missing |
| 19 | setQueryData › should not create a new query if query was not found and data is undefined | COVERED | B25 | Null result never creates (no value overload) |
| 20 | setQueryData › should not create a new query if query was not found and updater returns undefined | COVERED | B25 | Updater returning null creates nothing |
| 21 | setQueryData › should not update query data if data is undefined | COVERED | B25 | Null result leaves data unchanged |
| 22 | setQueryData › should not update query data if updater returns undefined | COVERED | B25 | Updater null leaves data unchanged |
| 23 | setQueryData › should accept an update function | COVERED | B25 | Updater receives old data |
| 24 | setQueryData › should set the new data without comparison if structuralSharing is set to false | FEATURE | structuralSharing option | Opt out of reuse of previous instance (§11 planned) |
| 25 | setQueryData › should apply a custom structuralSharing function when provided | FEATURE | structuralSharing option | Custom merge of old/new data (§11 planned) |
| 26 | setQueryData › should not set isFetching to false | PORT | B25 | setQueryData during fetch keeps fetchStatus fetching |
| 27 | setQueriesData › should update all existing, matching queries | FEATURE | getQueriesData/setQueriesData | Updates every match, returns [key,data] pairs |
| 28 | setQueriesData › should accept queryFilters | FEATURE | getQueriesData/setQueriesData | Filters incl. predicate select targets |
| 29 | setQueriesData › should not update non existing queries | FEATURE | getQueriesData/setQueriesData | Never creates missing queries |
| 30 | isFetching › should return length of fetching queries | COVERED | B32 | Count rises and falls with fetches |
| 31 | isMutating › should return length of mutating | COVERED | B32 | Count rises and falls with mutations |
| 32 | getQueryData › should return the query data if the query is found | COVERED | B24 | Reads cached data |
| 33 | getQueryData › should return undefined if the query is not found | COVERED | B24 | Null for missing key |
| 34 | getQueryData › should match exact by default | PORT | B24 | Prefix key must not return longer key's data |
| 35 | ensureQueryData › should return the cached query data if the query is found | COVERED | B26 | Cached data returned, no fetch |
| 36 | ensureQueryData › should return the cached query data if the query is found and cached query data is falsy | DIFFERS | B25 | null/nil means no data (T: Any); port with 0 or empty string |
| 37 | ensureQueryData › should call ensureQueryData and return its results if the query is not found | COVERED | B26 | Fetches when missing |
| 38 | ensureQueryData › should return the cached query data if the query is found and preFetchQuery in the background when revalidateIfStale is set | FEATURE | ensureQueryData revalidateIfStale | Returns cache, refetches stale data in background |
| 39 | ensureQueryData › should not fetch with initialData | PORT | D11 | initialData satisfies ensureQueryData, no queryFn call |
| 40 | query with static staleTime › should return the cached query data if the query is found | FEATURE | staleTime static | Static data never stale, even to fetchQuery |
| 41 | query with static staleTime › should return the cached query data if the query is found and cached query data is falsy | FEATURE | staleTime static | Falsy cached data returned (null is also DIFFERS B25) |
| 42 | query with static staleTime › should call queryFn and return its results if the query is not found | FEATURE | staleTime static | Missing data still fetched once |
| 43 | query with static staleTime › should not fetch when initialData is provided | FEATURE | staleTime static | initialData counts as fresh forever |
| 44 | query with static staleTime › should support manual background revalidation via a second query call | FEATURE | staleTime static | Later call with staleTime 0 refetches |
| 45 | ensureInfiniteQueryData › should return the cached query data if the query is found | FEATURE | ensureInfiniteQueryData | Returns cached InfiniteData without fetch |
| 46 | ensureInfiniteQueryData › should fetch the query and return its results if the query is not found | FEATURE | ensureInfiniteQueryData | Fetches first page when missing |
| 47 | ensureInfiniteQueryData › should return the cached query data if the query is found and preFetchQuery in the background when revalidateIfStale is set | FEATURE | ensureInfiniteQueryData, revalidateIfStale | Cached data, background refetch |
| 48 | infiniteQuery with static staleTime › should return the cached query data if the query is found | FEATURE | staleTime static | Static infinite data returned, no fetch |
| 49 | infiniteQuery with static staleTime › should fetch the query and return its results if the query is not found | FEATURE | staleTime static | Fetches first page when missing |
| 50 | getQueriesData › should return the query data for all matched queries | FEATURE | getQueriesData/setQueriesData | Pairs of key and data for prefix match |
| 51 | getQueriesData › should return empty array if queries are not found | FEATURE | getQueriesData/setQueriesData | Empty list for no match |
| 52 | getQueriesData › should accept query filters | FEATURE | getQueriesData/setQueriesData | Predicate filter selects queries |
| 53 | fetchQuery › should not type-error with strict query key | N/A | - | TS types |
| 54 | fetchQuery › should not retry by default | COVERED | D13 | Imperative fetch has retry 0 |
| 55 | fetchQuery › should return the cached data on cache hit | COVERED | B26 | Second call returns cached data |
| 56 | fetchQuery › should read from cache with static staleTime even if invalidated | FEATURE | staleTime static | Static ignores invalidation |
| 57 | fetchQuery › should be able to fetch when garbage collection time is set to 0 and then be removed | PORT | B14 | fetchQuery with gcTime 0: result, then removed |
| 58 | fetchQuery › should keep a query in cache if garbage collection time is Infinity | PORT | B14 | Infinite gcTime keeps entry |
| 59 | fetchQuery › should not force fetch | PORT | B26 | Existing fresh data beats initialData and fetch |
| 60 | fetchQuery › should only fetch if the data is older then the given stale time | PORT | B26 | Staleness boundary per call staleTime |
| 61 | fetchQuery › should allow new meta | FEATURE | meta | meta passed to queryFn, updated per call |
| 62 | query › should not type-error with strict query key | N/A | - | TS types |
| 63 | query › should not retry by default | COVERED | D13 | Imperative fetch has retry 0 |
| 64 | query › should return the cached data on cache hit | COVERED | B26 | Second call returns cached data |
| 65 | query › should fetch when disabled | PORT | B26 | enabled=false ignored by fetchQuery |
| 66 | query › should fetch when disabled by callback | FEATURE | enabled as function | enabled given as lambda |
| 67 | query › should fetch when disabled and apply select | FEATURE | select on fetchQuery | select applied to returned data |
| 68 | query › should fetch instead of returning initialData when disabled | PORT | D11 | initialData is stale at staleTime 0, so fetch runs |
| 69 | query › should throw when skipToken is provided and no cached data exists | FEATURE | skipToken | Missing-queryFn error, select not called |
| 70 | query › should return cached data when skipToken is provided | FEATURE | skipToken | Cached data returned with select |
| 71 | query › should return cached data when skipToken and enabled false are both provided | FEATURE | skipToken | Cached data returned |
| 72 | query › should throw when skipToken is provided with no cached data | FEATURE | skipToken | Missing-queryFn error |
| 73 | query › should fetch when enabled callback returns false | FEATURE | enabled as function | Callback ignored, fetches |
| 74 | query › should fetch when enabled callback returns true and cache is stale | FEATURE | enabled as function | Stale data refetched |
| 75 | query › should read from cache with static staleTime even if invalidated | FEATURE | staleTime static | Static ignores invalidation |
| 76 | query › should be able to fetch when garbage collection time is set to 0 and then be removed | PORT | B14 | fetchQuery with gcTime 0 then removed |
| 77 | query › should keep a query in cache if garbage collection time is Infinity | PORT | B14 | Infinite gcTime keeps entry |
| 78 | query › should not force fetch | PORT | B26 | Existing fresh data beats initialData |
| 79 | query › should only fetch if the data is older then the given stale time | PORT | B26 | Staleness boundary per call staleTime |
| 80 | query › should evaluate staleTime when provided as a function | FEATURE | staleTime as function | staleTime lambda gets the query |
| 81 | query › should allow new meta | FEATURE | meta | meta passed to queryFn, updated per call |
| 82 | query › should fetch when enabled is true and cache is stale | COVERED | B26 | Stale cache fetched |
| 83 | query › should propagate errors | COVERED | B26 | fetchQuery throws the error |
| 84 | query › should apply select when data is fresh in cache | FEATURE | select on fetchQuery | select applied to cached data |
| 85 | query › should apply select to freshly fetched data | FEATURE | select on fetchQuery | select applied to fetched data |
| 86 | fetchInfiniteQuery › should not type-error with strict query key | N/A | - | TS types |
| 87 | fetchInfiniteQuery › should return infinite query data | PORT | B33 | fetchInfiniteQuery returns and caches first page |
| 88 | infiniteQuery › should not type-error with strict query key | N/A | - | TS types |
| 89 | infiniteQuery › should return infinite query data | PORT | B33 | Same as fetchInfiniteQuery (alias name only) |
| 90 | infiniteQuery › should fetch when disabled | PORT | B33 | enabled=false ignored by imperative infinite fetch |
| 91 | infiniteQuery › should fetch when disabled and apply select | FEATURE | select on infinite queries | D16: no select for infinite in v0.1 |
| 92 | infiniteQuery › should return cached data when skipToken is provided | FEATURE | skipToken | Cached infinite data returned |
| 93 | infiniteQuery › should throw when skipToken is provided and no cached data exists | FEATURE | skipToken | Missing-queryFn error |
| 94 | infiniteQuery › should throw when skipToken is provided with no cached data | FEATURE | skipToken | Missing-queryFn error |
| 95 | infiniteQuery › should evaluate staleTime callback and refetch when it returns stale | FEATURE | staleTime as function | staleTime lambda gets the query |
| 96 | infiniteQuery › should read from cache with static staleTime even if invalidated | FEATURE | staleTime static | Static ignores invalidation |
| 97 | infiniteQuery › should apply select to infinite query data | FEATURE | select on infinite queries | D16: no select for infinite in v0.1 |
| 98 | prefetchInfiniteQuery › should not type-error with strict query key | N/A | - | TS types |
| 99 | prefetchInfiniteQuery › should return infinite query data | FEATURE | prefetchInfiniteQuery | Never-throwing first-page prefetch |
| 100 | prefetchInfiniteQuery › should prefetch multiple pages | FEATURE | prefetch pages: N | Prefetch N pages via getNextPageParam |
| 101 | prefetchInfiniteQuery › should stop prefetching if getNextPageParam returns undefined | FEATURE | prefetch pages: N | Loop ends early when no next param |
| 102 | infiniteQuery used for prefetching › should not type-error with strict query key | N/A | - | TS types |
| 103 | infiniteQuery used for prefetching › should return infinite query data | PORT | B33 | Fetch ignoring errors leaves first page cached |
| 104 | infiniteQuery used for prefetching › should prefetch multiple pages | FEATURE | prefetch pages: N | Fetch N pages in one call |
| 105 | infiniteQuery used for prefetching › should stop prefetching if getNextPageParam returns undefined | FEATURE | prefetch pages: N | Loop ends early when no next param |
| 106 | prefetchQuery › should not type-error with strict query key | N/A | - | TS types |
| 107 | prefetchQuery › should return undefined when an error is thrown | COVERED | B26 | prefetchQuery never throws |
| 108 | prefetchQuery › should be garbage collected after gcTime if unused | PORT | B14 | Prefetched entry removed after gcTime |
| 109 | query used for prefetching › should not type-error with strict query key | N/A | - | TS types |
| 110 | query used for prefetching › should resolve to undefined when error is caught with noop | COVERED | B26 | Error swallowed by caller; same as prefetch |
| 111 | query used for prefetching › should be garbage collected after gcTime if unused | PORT | B14 | Fetched entry removed after gcTime |
| 112 | removeQueries › should not crash when exact is provided | PORT | B29 | removeQueries with exact filter removes entry |
| 113 | cancelQueries › should revert queries to their previous state | DIFFERS | D14 | TanStack: caller resolves with old data; ours: cancellation error (state revert is B16) |
| 114 | cancelQueries › should not revert if revert option is set to false | FEATURE | cancelQueries revert:false | Leaves CancelledError in state; B16 reverts always |
| 115 | cancelQueries › should throw CancelledError for imperative methods when initial fetch is cancelled | COVERED | B16 | Pending+idle, caller gets cancellation error (D14) |
| 116 | refetchQueries › should not refetch if all observers are disabled | PORT | B28 | Disabled-only observers are skipped |
| 117 | refetchQueries › should refetch if at least one observer is enabled | PORT | B28 | One enabled observer is enough |
| 118 | refetchQueries › should refetch all queries when no arguments are given | DIFFERS | B28 | TanStack refetches active and inactive; ours default is active only |
| 119 | refetchQueries › should be able to refetch all fresh queries | PORT | B28 | type active + stale false filter |
| 120 | refetchQueries › should be able to refetch all stale queries | PORT | B28 | stale true filter; invalidation cancels in-flight |
| 121 | refetchQueries › should be able to refetch all stale and active queries | PORT | B28 | active + stale with cancelRefetch false |
| 122 | refetchQueries › should be able to refetch all active and inactive queries (queryClient.refetchQueries() | DIFFERS | B28 | TanStack no-filter refetches all; ours active only |
| 123 | refetchQueries › should be able to refetch all active and inactive queries (queryClient.refetchQueries({ type: "all" })) | PORT | B28 | type all refetches inactive too |
| 124 | refetchQueries › should be able to refetch only active queries | COVERED | B28 | Active-only refetch |
| 125 | refetchQueries › should be able to refetch only inactive queries | PORT | B28 | type inactive refetches only inactive |
| 126 | refetchQueries › should throw an error if throwOnError option is set to true | FEATURE | throwOnError | refetchQueries rethrows fetch error |
| 127 | refetchQueries › should resolve Promise immediately if query is paused | PORT | B18 | Offline refetch returns without waiting |
| 128 | refetchQueries › should not leave an unhandled rejection when a paused query is cancelled with throwOnError | FEATURE | throwOnError | Needs throwOnError; clear() while paused stays silent |
| 129 | refetchQueries › should refetch if query we are offline but query networkMode is always | PORT | B18 | networkMode always refetches offline |
| 130 | refetchQueries › should not refetch static queries | FEATURE | staleTime static | Static observers skipped by refetchQueries |
| 131 | invalidateQueries › should refetch active queries by default | COVERED | B27 | Active refetched, inactive not |
| 132 | invalidateQueries › should not refetch inactive queries by default | COVERED | B27 | Disabled/inactive not refetched |
| 133 | invalidateQueries › should not refetch active queries when "refetch" is "none" | COVERED | B27 | refetchType none |
| 134 | invalidateQueries › should refetch inactive queries when "refetch" is "inactive" | COVERED | B27 | refetchType inactive |
| 135 | invalidateQueries › should refetch active and inactive queries when "refetch" is "all" | COVERED | B27 | refetchType all |
| 136 | invalidateQueries › should not refetch disabled inactive queries even if "refetchType" is "all | PORT | B27 | Disabled-observer queries skipped |
| 137 | invalidateQueries › should not refetch inactive queries that have a skipToken queryFn even if "refetchType" is "all | FEATURE | skipToken | skipToken queries never refetched |
| 138 | invalidateQueries › should cancel ongoing fetches if cancelRefetch option is set (default value) | COVERED | B17 | Restarts running fetch; abort-signal part N/A |
| 139 | invalidateQueries › should not cancel ongoing fetches if cancelRefetch option is set to false | COVERED | B17 | Joins running fetch |
| 140 | invalidateQueries › should refetch static queries without data after invalidation | FEATURE | staleTime static | Static but errored/no data still refetches |
| 141 | invalidateQueries › should not refetch static queries after invalidation | FEATURE | staleTime static | Static data ignores invalidation refetch |
| 142 | resetQueries › should refetch active static queries after reset | FEATURE | staleTime static | Reset refetches active static query |
| 143 | resetQueries › should not refetch static queries when reset restores initial data | FEATURE | staleTime static | Initial data restored, no refetch |
| 144 | resetQueries › should notify listeners when a query is reset | FEATURE | queryCache.subscribe events | Cache listener gets updated event on reset |
| 145 | resetQueries › should reset query | COVERED | B30 | Back to pending + idle |
| 146 | resetQueries › should reset query data to initial data if set | COVERED | B30 | Back to initialData |
| 147 | resetQueries › should refetch queries matched by a state-dependent predicate | PORT | B30 | Predicate on error status; drop retryOnMount (FEATURE) |
| 148 | resetQueries › should refetch all active queries | PORT | B30 | Disabled observer not refetched; skipToken part FEATURE |
| 149 | focusManager and onlineManager › should notify queryCache and mutationCache if focused | COVERED | B10 | Focus refetches; online-only effects not triggered (spies N/A) |
| 150 | focusManager and onlineManager › should notify queryCache and mutationCache if online | COVERED | B10 | Reconnect refetches and resumes mutations (B43) |
| 151 | focusManager and onlineManager › should resume paused mutations when coming online | COVERED | B43 | Paused mutations run on reconnect |
| 152 | focusManager and onlineManager › should resume paused mutations in parallel | PORT | B43 | Unscoped paused mutations start together on reconnect |
| 153 | focusManager and onlineManager › should resume paused mutations one after the other when in the same scope when invoked manually at the same time | PORT | B42 | Same scope resumed in order via resumePausedMutations |
| 154 | focusManager and onlineManager › should resumePausedMutations when coming online after having called resumePausedMutations while offline | PORT | B43 | Manual resume offline is a no-op; reconnect runs it |
| 155 | focusManager and onlineManager › should resumePausedMutations when coming online after having restored cache (and resumed) while offline | FEATURE | hydration | Needs dehydrate/hydrate of paused mutations (§11) |
| 156 | focusManager and onlineManager › should notify queryCache after resumePausedMutations has finished when coming online | PORT | B43 | Query refetch on reconnect waits for paused mutations |
| 157 | focusManager and onlineManager › should notify queryCache and mutationCache after multiple mounts and single unmount | DIFFERS | D08 | TanStack ref-counts mount; ours: one unmount stops listening |
| 158 | focusManager and onlineManager › should not notify queryCache and mutationCache after multiple mounts/unmounts | COVERED | D08 | After unmount no triggers |
| 159 | setMutationDefaults › should update existing mutation defaults | FEATURE | getMutationDefaults | Needs getter; set replaces same key |
| 160 | setMutationDefaults › should return only matching defaults when multiple mutation defaults are set | FEATURE | getMutationDefaults | Getter returns only matching prefix |

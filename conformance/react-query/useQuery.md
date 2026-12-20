# useQuery.test.tsx

Source: `useQuery.test.tsx` @ TanStack Query commit `40991b1`. Total 160 tests: ADAPTER 68, CORE 71, N/A 13, MISSING 8.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useQuery › should stay idle after a cancelled retry delay (StrictMode: %s) | CORE | TQ_query_1_cancelledRetryDoesNotPauseItsReplacement | cancelled retry delay stays idle; StrictMode half is React-only |
| 2 | useQuery › should allow to set default data value | N/A | - | JS destructuring default value; nothing for the adapter to do |
| 3 | useQuery › should return the correct states for a successful query | ADAPTER | B05 | UI sees pending/fetching then success/idle; check state sequence |
| 4 | useQuery › should return the correct states for an unsuccessful query | ADAPTER | B06, B07 | UI sees pending, failureCount updates, then error; check sequence |
| 5 | useQuery › should set isFetchedAfterMount to true after a query has been fetched | CORE | W2_11_isFetchedAfterMountAndIsEnabled | isFetchedAfterMount flips after the mount fetch |
| 6 | useQuery › should not cancel an ongoing fetch when refetch is called with cancelRefetch=false if we have data already | CORE | B17 | refetch with cancelRefetch=false joins running fetch |
| 7 | useQuery › should cancel an ongoing fetch when refetch is called (cancelRefetch=true) if we have data already | CORE | B17 | refetch with cancelRefetch=true restarts when data exists |
| 8 | useQuery › should not cancel an ongoing fetch when refetch is called (cancelRefetch=true) if we do not have data yet | CORE | D14 | Divergence: D14 cancels a first load; TanStack joins when no data yet |
| 9 | useQuery › should be able to watch a query without providing a query function | CORE | TQ_queryObserver_32_observerWithoutQueryFnTracksTheCache | observer without queryFn tracks cache writes |
| 10 | useQuery › should pick up a query when re-mounting with gcTime 0 | ADAPTER | B14, TQ_query_21 | leave and re-enter composition with gcTime 0 picks query up again |
| 11 | useQuery › should not get into an infinite loop when removing a query with gcTime 0 and rerendering | ADAPTER | TQ_query_21 | removing gcTime-0 query must not cause a recomposition loop |
| 12 | useQuery › should fetch when refetchOnMount is false and nothing has been fetched yet | CORE | B09 | refetchOnMount false still fetches when nothing fetched yet |
| 13 | useQuery › should not fetch when refetchOnMount is false and data has been fetched already | CORE | B09 | refetchOnMount false skips fetch when data exists |
| 14 | useQuery › should be able to select a part of the data with select | ADAPTER | B21 | rememberQuery select parameter maps data for the UI |
| 15 | useQuery › should be able to select a part of the data with select in object syntax | CORE | B21 | select given inside options; same rule as row 14 |
| 16 | useQuery › should throw an error when a selector throws | CORE | W2_04_selectErrorsAndMemoisation | throwing selector gives error status |
| 17 | useQuery › should not re-run a stable select when it re-renders if selector throws an error | ADAPTER | TQ_queryObserver_21_cachedSelectErrorKeepsTheResultStable | recomposition must not re-run a stable throwing selector |
| 18 | useQuery › should track properties and only re-render when a tracked property changes | N/A | - | React proxy property tracking; Compose uses explicit notifyOnChangeProps |
| 19 | useQuery › should always re-render if we are tracking props but not using any | N/A | - | React proxy property tracking; Compose uses explicit notifyOnChangeProps |
| 20 | useQuery › should be able to remove a query | ADAPTER | B29 | UI sees fresh pending query after removeQueries then refetch |
| 21 | useQuery › should create a new query when refetching a removed query | CORE | B29, TQ_queryObserver_65_fetchOptimisticUsesTheGivenQueryFnAfterTheQueryIsRecreated | refetch after removal creates a new query |
| 22 | useQuery › should share equal data structures between query results | CORE | W2_13_structuralSharing | equal data keeps the same instance across results |
| 23 | useQuery › should use query function from hook when the existing query does not have a query function | CORE | TQ_queryObserver_65_fetchOptimisticUsesTheGivenQueryFnAfterTheQueryIsRecreated | observer queryFn used when cached query has none |
| 24 | useQuery › should update query stale state and refetch when invalidated with invalidateQueries | ADAPTER | B27 | UI sees isStale then refetched data after invalidateQueries |
| 25 | useQuery › should not update disabled query when refetching with refetchQueries | CORE | TQ_queryClient_116_noRefetchWhenAllObserversAreDisabled | refetchQueries skips disabled query |
| 26 | useQuery › should not refetch disabled query when invalidated with invalidateQueries | CORE | TQ_queryObserver_6_disabledQueryIsNotRefetchedByInvalidateAll | invalidateQueries skips disabled query |
| 27 | useQuery › should not fetch when switching to a disabled query | ADAPTER | B11, B22 | key and enabled change by state; new disabled key does not fetch |
| 28 | useQuery › should keep the previous data when placeholderData is set | ADAPTER | B20, W2_12 | key change by state keeps previous data as placeholder |
| 29 | useQuery › should keep the previous data when placeholderData is set and select fn transform is used | ADAPTER | TQ_queryObserver_50_placeholderGetsPreviousDataWithSelect | key change with select keeps previous selected data |
| 30 | useQuery › should keep the previous queryKey (from prevQuery) between multiple pending queries when placeholderData is set and select fn transform is used | CORE | TQ_queryObserver_49_placeholderGetsThePreviousQueryWithSelect | previous queryKey kept across several pending keys |
| 31 | useQuery › should show placeholderData between multiple pending queries when select fn transform is used | ADAPTER | TQ_queryObserver_51_stableSelectIsNotRerunForPreviousDataPlaceholder | UI keeps placeholder through several key changes with select |
| 32 | useQuery › should transition to error state when placeholderData is set | ADAPTER | B20, B06 | placeholder shown then error state on new key |
| 33 | useQuery › should not show initial data from next query if placeholderData is set | ADAPTER | B19, B20 | new key with initialData must not flash as placeholder |
| 34 | useQuery › should keep the previous data on disabled query when placeholderData is set | ADAPTER | B20, B11 | disabled key change keeps previous data; refetch replaces it |
| 35 | useQuery › should keep the previous data on disabled query when placeholderData is set and switching query key multiple times | ADAPTER | B20, B11 | disabled query keeps previous data over many key changes |
| 36 | useQuery › should use the correct query function when components use different configurations | ADAPTER | B01, B23 | two composables, same key, different queryFn; first fetch wins |
| 37 | useQuery › should be able to set different stale times for a query | ADAPTER | B08, B09 | two composables with different staleTime on one key |
| 38 | useQuery › should re-render when a query becomes stale | ADAPTER | B08 | UI recomposes when data turns stale with no fetch |
| 39 | useQuery › should re-render disabled observers when other observers trigger a query (#8741) | ADAPTER | TQ_queryObserver_33_setOptionsOnADisabledObserverThenExternalFetch | disabled observer recomposes when another observer fetches its key |
| 40 | useQuery › notifyOnChangeProps › should not re-render when it should only re-render only data change and the selected data did not change | ADAPTER | TQ_queryObserver_39_notifyOnChangePropsFunctionNotifiesWhenAWatchedPropChanged | notifyOnChangeProps data plus select; count recompositions |
| 41 | useQuery › notifyOnChangeProps › should not re-render when it should only re-render on data changes and the data did not change | ADAPTER | B04, TQ_queryObserver_40_notifyOnChangePropsFunctionIsSilentWhenWatchedPropsDidNotChange | notifyOnChangeProps data; equal refetch causes no recomposition |
| 42 | useQuery › notifyOnChangeProps › function › should not re-render when it should only re-render on data changes and the data did not change | ADAPTER | TQ_queryObserver_40_notifyOnChangePropsFunctionIsSilentWhenWatchedPropsDidNotChange | function form of notifyOnChangeProps; count recompositions |
| 43 | useQuery › notifyOnChangeProps › function › should not re-render when change props are not actively being tracked | ADAPTER | TQ_queryObserver_40_notifyOnChangePropsFunctionIsSilentWhenWatchedPropsDidNotChange | function returning empty list stops recompositions |
| 44 | useQuery › should not override initial data in dependent queries | CORE | D11_initialDataFillsAnyQueryWithoutData | two disabled queries keep their initialData as success |
| 45 | useQuery › should update query options | CORE | TQ_query_27_metaIsReplacedByLaterOptions | later observer options replace query options |
| 46 | useQuery › should batch re-renders | ADAPTER | B01 | two rememberQuery on one key; count recompositions (expect 2) |
| 47 | useQuery › should render latest data even if react has discarded certain renders | N/A | - | React discarded renders; no Compose equivalent |
| 48 | useQuery › should start with status pending, fetchStatus idle if enabled is false | ADAPTER | B11, B05 | disabled query renders pending/idle; enabled one pending/fetching |
| 49 | useQuery › should be in "pending" state by default | ADAPTER | B05 | first frame is pending before any fetch result |
| 50 | useQuery › should not refetch query on focus when `enabled` is set to `false` | CORE | B10, B11 | disabled query not refetched on focus |
| 51 | useQuery › should not refetch stale query on focus when `refetchOnWindowFocus` is set to `false` | CORE | B10 | refetchOnFocus false skips stale query |
| 52 | useQuery › should not refetch stale query on focus when `refetchOnWindowFocus` is set to a function that returns `false` | CORE | TQ_queryObserver_62_refetchOnFocusFunctionReturningFalseDoesNotRefetch | refetchOnFocus function returning false |
| 53 | useQuery › should not refetch fresh query on focus when `refetchOnWindowFocus` is set to `true` | CORE | B10 | refetchOnFocus true skips fresh query |
| 54 | useQuery › should refetch fresh query on focus when `refetchOnWindowFocus` is set to `always` | CORE | TQ_queryObserver_63_refetchOnFocusFunctionReturningAlwaysRefetchesFreshData | refetchOnFocus always refetches fresh query |
| 55 | useQuery › should calculate focus behavior for `refetchOnWindowFocus` depending on function | CORE | TQ_queryObserver_61_refetchOnFocusFunctionReturningTrueRefetchesStaleData | refetchOnFocus function decides per query |
| 56 | useQuery › should refetch fresh query when refetchOnMount is set to always | CORE | B09 | refetchOnMount always refetches fresh data |
| 57 | useQuery › should refetch stale query when refetchOnMount is set to true | CORE | B09 | refetchOnMount true refetches stale data |
| 58 | useQuery › should set status to error if queryFn throws | CORE | B06 | queryFn throws gives error status |
| 59 | useQuery › should throw error if queryFn throws and throwOnError is in use | N/A | - | throwOnError rethrows into React error boundary |
| 60 | useQuery › should throw error if queryFn rejects with a falsy error and throwOnError is in use | N/A | - | throwOnError with falsy error into React error boundary |
| 61 | useQuery › should update with data if we observe no properties and throwOnError | CORE | W2_05_throwOnError, TQ_queryObserver_67_throwOnErrorAlsoWatchesTheError | throwOnError set but success data still delivered |
| 62 | useQuery › should set status to error instead of throwing when error should not be thrown | CORE | W2_05_throwOnError | throwOnError function returning false keeps error status |
| 63 | useQuery › should throw error instead of setting status when error should be thrown | N/A | - | throwOnError function true rethrows into error boundary |
| 64 | useQuery › should continue retries when observers unmount and remount while waiting for a retry (#3031) | ADAPTER | TQ_queryObserver_35_leavingStopsRetries | leave and re-enter during retry wait; retries continue |
| 65 | useQuery › should restart when observers unmount and remount while waiting for a retry when query was cancelled in between (#3031) | ADAPTER | TQ_query_16_cancelledQueryCanBeRefetched | leave, cancel, re-enter during retry wait restarts fetch |
| 66 | useQuery › should always fetch if refetchOnMount is set to always | CORE | B09 | refetchOnMount always fetches on every mount |
| 67 | useQuery › should fetch if initial data is set | CORE | B19 | initialData without staleTime still fetches |
| 68 | useQuery › should not fetch if initial data is set with a stale time | CORE | B19 | initialData with staleTime does not fetch |
| 69 | useQuery › should fetch if initial data updated at is older than stale time | CORE | B19 | initialDataUpdatedAt older than staleTime fetches |
| 70 | useQuery › should fetch if "initial data updated at" is exactly 0 | CORE | TQ_query_41_initialDataUpdatedAtZeroIsKept | initialDataUpdatedAt of 0 counts as old data |
| 71 | useQuery › should keep initial data when the query key changes | ADAPTER | B19, B22 | key change by state keeps initialData shown |
| 72 | useQuery › should keep initialData visible alongside the error when a refetch fails | CORE | B06 | failed refetch keeps initialData next to error |
| 73 | useQuery › should retry specified number of times | CORE | B07 | retry count honoured |
| 74 | useQuery › should not retry if retry function `false` | CORE | B07 | retry predicate false stops retrying |
| 75 | useQuery › should extract retryDelay from error | CORE | B07 | retryDelay function reads the error |
| 76 | useQuery › should continue retry after focus regain | CORE | TQ_query_4_retryContinuesAfterFocusComesBack | retry pauses while unfocused, continues on focus |
| 77 | useQuery › should fetch on mount when a query was already created with setQueryData | CORE | B09, B25 | query made by setQueryData is refetched on mount |
| 78 | useQuery › should refetch after focus regain | CORE | B10 | focus regain refetches stale query |
| 79 | useQuery › should refetch if stale after a prefetch | CORE | B26, B09 | stale prefetched data refetched on mount |
| 80 | useQuery › should not refetch if not stale after a prefetch | CORE | B26, B09 | fresh prefetched data not refetched on mount |
| 81 | useQuery › should reset failureCount on successful fetch | ADAPTER | B07 | UI sees failureCount rise during retries then reset to 0 on success |
| 82 | useQuery › should use prefetched data for dependent query | ADAPTER | B26 | prefetch in UI then dependent query renders cached data without refetch |
| 83 | useQuery › should support dependent queries via the enable config option | ADAPTER | B11 | second query enabled by first query's data in the same composable |
| 84 | useQuery › should mark query as fetching, when using initialData | CORE | B19 | stale initialData still fetches; isFetching true on first result |
| 85 | useQuery › should initialize state properly, when initialData is falsy | CORE | D11 | falsy initialData (0/false) still counts as success data |
| 86 | useQuery › should show the correct data when switching keys with initialData, placeholderData & staleTime | ADAPTER | B22 | key prop change; rendered data per key with initial and placeholder data |
| 87 | useQuery › should persist data when enabled is changed to false | ADAPTER | B11 | enabled toggled by state; data stays rendered |
| 88 | useQuery › should support enabled:false in query object syntax | CORE | B11_disabledQueryFetchesOnlyOnRefetch | disabled query does not fetch |
| 89 | useQuery › should init to status:pending, fetchStatus:idle when enabled is false | ADAPTER | B11 | first frame of a disabled query is pending + idle |
| 90 | useQuery › should not schedule garbage collection, if gcTimeout is set to `Infinity` | CORE | TQ_queryClient_58_fetchWithInfiniteGcTimeIsKept | leave composition; infinite gcTime keeps query |
| 91 | useQuery › should schedule garbage collection, if gcTimeout is not set to infinity | ADAPTER | B14 | leaving composition starts gc timer; query removed after gcTime |
| 92 | useQuery › should not cause memo churn when data does not change | ADAPTER | W2_13 | equal refetched data keeps same reference across recompositions |
| 93 | useQuery › should update data upon interval changes | ADAPTER | B12 | refetchInterval changed by state between recompositions takes effect |
| 94 | useQuery › should refetch in an interval depending on function result | CORE | TQ_queryObserver_37_refetchesAtTheIntervalReturnedByAFunction | interval function result controls polling |
| 95 | useQuery › should not interval fetch with a refetchInterval of 0 | CORE | B12 | interval 0 means no polling |
| 96 | useQuery › should accept an empty string as query key | CORE | B01 | empty string key works |
| 97 | useQuery › should accept an object as query key | CORE | B01_keysCompareByContentAndMatchByPrefix | map/object key works |
| 98 | useQuery › should refetch if any query instance becomes enabled | ADAPTER | TQ_queryClient_117_refetchWhenOneObserverIsEnabled | two composables; one flips enabled by state and triggers fetch |
| 99 | useQuery › should use placeholder data while the query loads | ADAPTER | B20 | rendered sequence placeholder then real data |
| 100 | useQuery › should use placeholder data even for disabled queries | ADAPTER | B20 | disabled query renders placeholder; enabling then fetches |
| 101 | useQuery › should run placeholder data through select | CORE | B20 | placeholder passes through select |
| 102 | useQuery › should run placeholder data function result through select | CORE | TQ_queryObserver_50_placeholderGetsPreviousDataWithSelect | placeholder function result passes through select |
| 103 | useQuery › should only run select when dependencies change if memoized | ADAPTER | TQ_queryObserver_19_selectDoesNotRunAgainWhenDataAndSelectorAreUnchanged | remembered select lambda not rerun on recomposition; SwiftUI differs: closure identity |
| 104 | useQuery › should always return the correct state from select | ADAPTER | TQ_queryObserver_18_selectRunsAgainWhenSelectorChanges | select changed by state between recompositions shows right value |
| 105 | useQuery › should structurally share data in select | CORE | W2_13_structuralSharing | selected result keeps reference when equal |
| 106 | useQuery › should cancel the query function when there are no more subscriptions | ADAPTER | TQ_query_11_cancelOnUnsubscribeStopsAFetchStartedByFetchQuery | leaving composition during fetch cancels a cancellable fetch |
| 107 | useQuery › should cancel the query if the signal was consumed and there are no more subscriptions | N/A | - | JS AbortSignal consumption detail; core cancel covered by TQ_query_43 |
| 108 | useQuery › should refetch when quickly switching to a failed query | ADAPTER | B22 | quick key switches back to failed key refetches; rendered states |
| 109 | useQuery › should update query state and refetch when reset with resetQueries | ADAPTER | B30 | UI shows pending again then new data after resetQueries |
| 110 | useQuery › should update query state and not refetch when resetting a disabled query with resetQueries | ADAPTER | B30 | disabled query in UI returns to pending, no refetch |
| 111 | useQuery › should only call the query hash function once each render | ADAPTER | W2_14 | hash fn called once per recomposition, not more |
| 112 | useQuery › should hash query keys that contain bigints given a supported query hash function | CORE | W2_14_queryHashAndQueryKeyHashFn | custom key hash function handles special key parts |
| 113 | useQuery › should refetch when changed enabled to true in error state | ADAPTER | B11 | enabled flipped by state after error refetches |
| 114 | useQuery › should refetch when query key changed when previous status is error | ADAPTER | B22 | key prop change from errored query fetches new key |
| 115 | useQuery › should refetch when query key changed when switching between erroneous queries | ADAPTER | B22 | switching between two failing keys refetches each |
| 116 | useQuery › should have no error in pending state when refetching after error occurred | ADAPTER | D10 | after error, refetch by key change renders pending with no error |
| 117 | useQuery › networkMode online › should not start fetching online queries if you are offline | ADAPTER | B18 | UI shows paused fetchStatus offline, fetches on reconnect |
| 118 | useQuery › networkMode online › should not refetch online queries if you are offline | ADAPTER | B18 | invalidation offline renders paused with old data |
| 119 | useQuery › networkMode online › should not refetch online queries if you are offline and refocus | CORE | B18 | focus while offline does not start fetch |
| 120 | useQuery › networkMode online › should not refetch online queries while already paused | CORE | B18 | paused query not restarted by another refetch trigger |
| 121 | useQuery › networkMode online › should not refetch online queries while already paused if data is in the cache | CORE | B18 | paused with cached data stays paused |
| 122 | useQuery › networkMode online › should not get online queries stuck in fetching state when pausing multiple times | CORE | B18_offlineFetchesPauseAndContinueOnReconnect | repeated offline/online toggles settle to idle |
| 123 | useQuery › networkMode online › should pause retries of online queries if you are offline | CORE | B18 | retries pause offline, continue on reconnect |
| 124 | useQuery › networkMode online › should not fetch online queries if paused initial load and we go online after unmount | ADAPTER | TQ_query_7_pausedInitialFetchIsCancelledWhenLastObserverLeaves | leave composition while paused; reconnect does not fetch |
| 125 | useQuery › networkMode online › should re-fetch online queries if paused and we go online even if already unmounted (because not cancelled) | ADAPTER | B15 | leave composition while paused refetch; reconnect still fetches |
| 126 | useQuery › networkMode online › should not fetch online queries if paused and we go online when cancelled and no refetchOnReconnect | CORE | B16 | cancelled paused query not resumed on reconnect |
| 127 | useQuery › networkMode online › should fetch online queries if paused and we go online even if already unmounted when refetch was not cancelled | ADAPTER | B15 | leave composition; uncancelled paused refetch resumes online |
| 128 | useQuery › networkMode always › should start fetching always queries even if you are offline | CORE | TQ_queryClient_129_networkModeAlwaysRefetchesOffline | always mode fetches offline |
| 129 | useQuery › networkMode always › should not pause retries of always queries | CORE | B18 | always mode retries offline without pausing |
| 130 | useQuery › networkMode offlineFirst › should start fetching offlineFirst queries if you are offline, but pause retries | CORE | W2_07_offlineFirstRunsTheFirstAttemptOffline | first attempt runs offline, retries pause |
| 131 | useQuery › subscribed › should be able to toggle subscribed | MISSING | `subscribed` option | no subscribed option in core or rememberQuery |
| 132 | useQuery › subscribed › should not optimistically show fetching when unsubscribed | MISSING | `subscribed` option | needs subscribed=false observer mode |
| 133 | useQuery › subscribed › should not be attached to the query when subscribed is false | MISSING | `subscribed` option | needs subscribed=false observer mode |
| 134 | useQuery › subscribed › should not re-render when data is added to the cache when subscribed is false | MISSING | `subscribed` option | needs subscribed=false; would check no recomposition |
| 135 | useQuery › should have status=error on mount when a query has failed | ADAPTER | B06 | first rendered frame after failed fetch shows error |
| 136 | useQuery › should respect updatedAt in setQueryData | CORE | B25 | setQueryData updatedAt sets dataUpdatedAt |
| 137 | useQuery › should increase errorUpdateCount on each fetch failure | CORE | D04 | errorUpdateCount increments per failure |
| 138 | useQuery › should use provided custom queryClient | ADAPTER | - | rememberQuery client parameter overrides LocalQueryClient |
| 139 | useQuery › should be notified of updates between create and subscribe | ADAPTER | TQ_queryObserver_76_getOptimisticResultUpdatesTheCurrentResult | write before subscribe (first composition) still reaches UI |
| 140 | useQuery › should reuse same data object reference when queryKey changes back to some cached data | ADAPTER | B22 | key switch back renders same cached data instance |
| 141 | useQuery › should reuse same data object reference when queryKey changes and placeholderData is present | ADAPTER | W2_12 | key switch with keep-previous placeholder keeps data reference |
| 142 | useQuery › should not cause an infinite render loop when using unstable callback ref | N/A | - | React callback-ref/setState loop; no Compose equivalent |
| 143 | useQuery › should keep the previous data when placeholderData is set and cache is used | ADAPTER | W2_12 | key switching with keep-previous placeholder; rendered sequence and isPlaceholderData |
| 144 | useQuery › should throw in case of bad arguments to enhance DevX | N/A | - | JS bad-argument check; typed API prevents it |
| 145 | useQuery › should respect skipToken and refetch when skipToken is taken away | ADAPTER | W2_03 | queryFn switched from skipToken by state starts fetch |
| 146 | useQuery › should allow enabled: true and queryFn: skipToken | CORE | W2_03_skipTokenNeverFetches | skipToken with enabled true does not fetch |
| 147 | useQuery › should return correct optimistic result when fetching after error | ADAPTER | W3_13 | refetch after error; first frame optimistic result correct |
| 148 | useQuery › should pick up an initialPromise | MISSING | `HydrationBoundary` + pending-query dehydration | needs dehydrated pending query promise |
| 149 | useQuery › should retry failed initialPromise on the client | MISSING | `HydrationBoundary` + pending-query dehydration | needs dehydrated pending query promise |
| 150 | useQuery › should console.error when there is no queryFn | CORE | D09 | missing queryFn is a query error, not a log |
| 151 | useQuery › should retry on mount when throwOnError returns false | CORE | W2_05_throwOnError | errored query refetches on mount when not thrown |
| 152 | useQuery › should retry on mount when throwOnError returns false for a falsy error | CORE | W2_05 | same rule for falsy error; JS-specific edge |
| 153 | useQuery › should not retry on mount when throwOnError function returns true | N/A | - | error boundary prevents retry-on-mount; no boundary in adapters |
| 154 | useQuery › should handle throwOnError function based on actual error state | N/A | - | throwOnError rendering into error boundary |
| 155 | useQuery › should pass the query to retryOnMount callback | MISSING | `retryOnMount` function form (core) | core retryOnMount is Boolean only |
| 156 | useQuery › should not call retryOnMount callback when the query has data | MISSING | `retryOnMount` function form (core) | core retryOnMount is Boolean only |
| 157 | useQuery › should not fetch for the duration of the restoring period when isRestoring is true | ADAPTER | W5_05_observersWaitWhileTheCacheIsRestored | rememberQuery does not fetch while restoring; fetches after |
| 158 | useQuery › should not fetch the previous key when a hidden Activity with a changed key is revealed | N/A | - | React Activity |
| 159 | useQuery › should not loop when a query with select and keepPreviousData is disabled | ADAPTER | W2_12 | no recomposition loop with select + keep-previous + disabled |
| 160 | useQuery › should settle as placeholder data when select maps keepPreviousData to undefined | CORE | TQ_queryObserver_79_placeholderKeptWhenSelectMapsItToNull | placeholder kept when select maps to null |

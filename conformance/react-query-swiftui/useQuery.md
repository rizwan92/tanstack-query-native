# useQuery.test.tsx

Source: `useQuery.test.tsx` @ TanStack Query commit `40991b1`. Total 160 tests: ADAPTER 62, CORE 67, N/A 13, MISSING 18.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useQuery › should stay idle after a cancelled retry delay (StrictMode: %s) | CORE | test_TQ_query_1_cancelledRetryDoesNotPauseReplacement | cancelled retry delay stays idle; StrictMode half is React-only |
| 2 | useQuery › should allow to set default data value | N/A | - | JS destructuring default; Swift uses `result.data ?? value` |
| 3 | useQuery › should return the correct states for a successful query | ADAPTER | test_RQ_useQuery_3_correctStatesForSuccessfulQuery | view sees pending/fetching then success/idle with all fields |
| 4 | useQuery › should return the correct states for an unsuccessful query | ADAPTER | test_RQ_useQuery_4_correctStatesForUnsuccessfulQuery | view sees pending, failureCount 1, then error with failureCount 2 |
| 5 | useQuery › should set isFetchedAfterMount to true after a query has been fetched | CORE | test_W2_11_isFetchedAfterMountAndIsEnabled | isFetchedAfterMount flips after the mount fetch |
| 6 | useQuery › should not cancel an ongoing fetch when refetch is called with cancelRefetch=false if we have data already | CORE | test_B17_cancelRefetchRestartsOrJoins | cancelRefetch=false joins the running fetch |
| 7 | useQuery › should cancel an ongoing fetch when refetch is called (cancelRefetch=true) if we have data already | CORE | test_B17_cancelRefetchRestartsOrJoins | cancelRefetch=true restarts when data exists |
| 8 | useQuery › should not cancel an ongoing fetch when refetch is called (cancelRefetch=true) if we do not have data yet | CORE | test_B17_cancelRefetchCancelsFirstLoad | Divergence D14: Swift cancels a first load; TanStack joins it |
| 9 | useQuery › should be able to watch a query without providing a query function | CORE | test_TQ_queryObserver_32_watchesQueryWithoutQueryFunction | observer without queryFn tracks cache writes |
| 10 | useQuery › should pick up a query when re-mounting with gcTime 0 | ADAPTER | test_RQ_useQuery_10_picksUpQueryWhenRemountingWithGcTimeZero | view swapped by identity picks up the gcTime-0 query |
| 11 | useQuery › should not get into an infinite loop when removing a query with gcTime 0 and rerendering | ADAPTER | test_RQ_useQuery_11_noInfiniteLoopWhenRemovingGcTimeZeroQueryAndRerendering | removeQueries plus re-render refetches once, no render loop |
| 12 | useQuery › should fetch when refetchOnMount is false and nothing has been fetched yet | CORE | test_B09_refetchOnMountRule | refetchOnMount false still fetches with no data |
| 13 | useQuery › should not fetch when refetchOnMount is false and data has been fetched already | CORE | test_B09_refetchOnMountRule | refetchOnMount false skips fetch when data exists |
| 14 | useQuery › should be able to select a part of the data with select | ADAPTER | test_RQ_useQuery_14_selectsPartOfTheData | `@Query(options, select:)` maps data for the view |
| 15 | useQuery › should be able to select a part of the data with select in object syntax | CORE | test_B21_selectPerObserverSharesOneFetch | Swift select is a wrapper parameter, not an options field |
| 16 | useQuery › should throw an error when a selector throws | CORE | test_W2_04_selectErrorsAndMemoisation | core throwing select gives error; `@Query` select is non-throwing |
| 17 | useQuery › should not re-run a stable select when it re-renders if selector throws an error | MISSING | adapter: stable/throwing `select` on `@Query` | closures have no identity; every update re-runs select (W2-04 version bump) |
| 18 | useQuery › should track properties and only re-render when a tracked property changes | N/A | - | React proxy property tracking |
| 19 | useQuery › should always re-render if we are tracking props but not using any | N/A | - | React proxy property tracking |
| 20 | useQuery › should be able to remove a query | ADAPTER | test_RQ_useQuery_20_ableToRemoveAQuery | view sees pending again after removeQueries, then data 2 |
| 21 | useQuery › should create a new query when refetching a removed query | CORE | test_TQ_queryObserver_65_fetchOptimisticUsesGivenQueryFnAfterQueryRecreated | refetch after removal creates a new query |
| 22 | useQuery › should share equal data structures between query results | CORE | test_W2_13_structuralSharing | equal data keeps the same instance |
| 23 | useQuery › should use query function from hook when the existing query does not have a query function | CORE | test_TQ_queryObserver_65_fetchOptimisticUsesGivenQueryFnAfterQueryRecreated | observer queryFn used when cached query has none |
| 24 | useQuery › should update query stale state and refetch when invalidated with invalidateQueries | ADAPTER | test_RQ_useQuery_24_updatesStaleStateAndRefetchesWhenInvalidated | view sees stale+fetching, then fresh data 2 |
| 25 | useQuery › should not update disabled query when refetching with refetchQueries | CORE | test_TQ_queryClient_116_disabledOnlyObserversAreSkipped | refetchQueries skips disabled query |
| 26 | useQuery › should not refetch disabled query when invalidated with invalidateQueries | CORE | test_TQ_queryObserver_6_disabledIsNotRefetchedByInvalidateAll | invalidateQueries skips disabled query |
| 27 | useQuery › should not fetch when switching to a disabled query | ADAPTER | test_RQ_useQuery_27_doesNotFetchWhenSwitchingToDisabledQuery | props change key and enabled; new disabled key does not fetch |
| 28 | useQuery › should keep the previous data when placeholderData is set | ADAPTER | test_RQ_useQuery_28_keepsPreviousDataWithPlaceholderData | key change keeps previous data as placeholder |
| 29 | useQuery › should keep the previous data when placeholderData is set and select fn transform is used | ADAPTER | test_RQ_useQuery_29_keepsPreviousDataWithPlaceholderDataAndSelect | same with select |
| 30 | useQuery › should keep the previous queryKey (from prevQuery) between multiple pending queries when placeholderData is set and select fn transform is used | CORE | test_TQ_queryObserver_49_placeholderFunctionGetsPreviousQueryWithSelect | previous query kept across several pending keys |
| 31 | useQuery › should show placeholderData between multiple pending queries when select fn transform is used | ADAPTER | test_RQ_useQuery_31_showsPlaceholderBetweenSeveralPendingQueriesWithSelect | placeholder stays through three key changes with select |
| 32 | useQuery › should transition to error state when placeholderData is set | ADAPTER | test_RQ_useQuery_32_transitionsToErrorStateWithPlaceholderData | placeholder shown, then error without data |
| 33 | useQuery › should not show initial data from next query if placeholderData is set | ADAPTER | test_RQ_useQuery_33_doesNotShowInitialDataOfNextQueryAsPlaceholder | new key shows its initialData, not placeholder |
| 34 | useQuery › should keep the previous data on disabled query when placeholderData is set | ADAPTER | test_RQ_useQuery_34_keepsPreviousDataOnDisabledQuery | disabled key change keeps previous data; refetch replaces it |
| 35 | useQuery › should keep the previous data on disabled query when placeholderData is set and switching query key multiple times | ADAPTER | test_RQ_useQuery_35_keepsPreviousDataOnDisabledQueryOverSeveralKeyChanges | disabled query keeps previous data over two key changes |
| 36 | useQuery › should use the correct query function when components use different configurations | ADAPTER | test_RQ_useQuery_36_usesCorrectQueryFunctionWithDifferentConfigurations | two views, one key; refetch uses first view's queryFn |
| 37 | useQuery › should be able to set different stale times for a query | ADAPTER | test_RQ_useQuery_37_differentStaleTimesForOneQuery | two views with staleTime 100 and 10 on one key |
| 38 | useQuery › should re-render when a query becomes stale | ADAPTER | test_RQ_useQuery_38_rerendersWhenQueryBecomesStale | view redraws when data turns stale without a fetch |
| 39 | useQuery › should re-render disabled observers when other observers trigger a query (#8741) | ADAPTER | test_RQ_useQuery_39_rerendersDisabledObserverWhenAnotherObserverFetches | disabled view shows fetching then idle |
| 40 | useQuery › notifyOnChangeProps › should not re-render when it should only re-render only data change and the selected data did not change | MISSING | core: untracked `QueryObserver.result` reads for `@Query` | view redraws on any result change; notifyOnChangeProps only filters listeners |
| 41 | useQuery › notifyOnChangeProps › should not re-render when it should only re-render on data changes and the data did not change | MISSING | core: untracked `QueryObserver.result` reads for `@Query` | same; listener filtering covered by test_B04_equalDataDoesNotEmitAgain |
| 42 | useQuery › notifyOnChangeProps › function › should not re-render when it should only re-render on data changes and the data did not change | MISSING | core: untracked `QueryObserver.result` reads for `@Query` | same; core test_TQ_queryObserver_40_functionPropsThatDidNotChangeDoNotNotify |
| 43 | useQuery › notifyOnChangeProps › function › should not re-render when change props are not actively being tracked | MISSING | core: untracked `QueryObserver.result` reads for `@Query` | same; empty-list function still redraws the view |
| 44 | useQuery › should not override initial data in dependent queries | CORE | test_B19_initialDataFillsExistingEmptyQuery | disabled queries keep their initialData (D11) |
| 45 | useQuery › should update query options | CORE | test_TQ_query_27_metaReplacedByLaterOptions | later observer options replace query options |
| 46 | useQuery › should batch re-renders | ADAPTER | test_RQ_useQuery_46_batchesRerenders | two `@Query` on one key; results arrive in one render |
| 47 | useQuery › should render latest data even if react has discarded certain renders | N/A | - | React discarded renders |
| 48 | useQuery › should start with status pending, fetchStatus idle if enabled is false | ADAPTER | test_RQ_useQuery_48_startsPendingIdleWhenDisabled | disabled view pending/idle; enabled view pending/fetching |
| 49 | useQuery › should be in "pending" state by default | ADAPTER | test_RQ_useQuery_49_pendingByDefault | first frame is pending |
| 50 | useQuery › should not refetch query on focus when `enabled` is set to `false` | CORE | test_B11_disabledNeverFetchesButRefetchDoes | disabled query not refetched on focus |
| 51 | useQuery › should not refetch stale query on focus when `refetchOnWindowFocus` is set to `false` | CORE | test_B10_refetchOnFocusAndReconnectForActiveQueries | refetchOnFocus never skips stale query |
| 52 | useQuery › should not refetch stale query on focus when `refetchOnWindowFocus` is set to a function that returns `false` | CORE | test_TQ_queryObserver_62_focusFunctionReturningFalse | function returning never |
| 53 | useQuery › should not refetch fresh query on focus when `refetchOnWindowFocus` is set to `true` | CORE | test_B10_refetchOnFocusAndReconnectForActiveQueries | ifStale skips fresh query |
| 54 | useQuery › should refetch fresh query on focus when `refetchOnWindowFocus` is set to `always` | CORE | test_TQ_queryObserver_63_focusFunctionReturningAlwaysEvenWhenFresh | always refetches fresh query |
| 55 | useQuery › should calculate focus behavior for `refetchOnWindowFocus` depending on function | CORE | test_TQ_queryObserver_61_focusFunctionReturningTrue | function decides per query |
| 56 | useQuery › should refetch fresh query when refetchOnMount is set to always | CORE | test_B09_refetchOnMountRule | refetchOnMount always refetches fresh data |
| 57 | useQuery › should refetch stale query when refetchOnMount is set to true | CORE | test_B09_refetchOnMountRule | refetchOnMount true refetches stale data |
| 58 | useQuery › should set status to error if queryFn throws | CORE | test_B06_errorWithAndWithoutData | throwing queryFn gives error status |
| 59 | useQuery › should throw error if queryFn throws and throwOnError is in use | N/A | - | throwOnError rethrows into React error boundary |
| 60 | useQuery › should throw error if queryFn rejects with a falsy error and throwOnError is in use | N/A | - | falsy JS rejection into React error boundary |
| 61 | useQuery › should update with data if we observe no properties and throwOnError | CORE | test_W2_05_throwOnError, test_TQ_queryObserver_67_errorIsWatchedWithThrowOnError | throwOnError set but success data still delivered |
| 62 | useQuery › should set status to error instead of throwing when error should not be thrown | CORE | test_W2_05_throwOnError | throwOnError function returning false keeps error status |
| 63 | useQuery › should throw error instead of setting status when error should be thrown | N/A | - | throwOnError function true rethrows into error boundary |
| 64 | useQuery › should continue retries when observers unmount and remount while waiting for a retry (#3031) | ADAPTER | test_RQ_useQuery_64_continuesRetriesWhenObserversRemountDuringRetryWait | view leaves and returns during retry wait; mount refetch plus retries, 4 calls |
| 65 | useQuery › should restart when observers unmount and remount while waiting for a retry when query was cancelled in between (#3031) | ADAPTER | test_RQ_useQuery_65_restartsWhenRemountedAfterCancelDuringRetryWait | view leaves, cancelQueries, returns; restarts fetch with 2 retries, 4 calls |
| 66 | useQuery › should always fetch if refetchOnMount is set to always | CORE | test_B09_refetchOnMountRule | refetchOnMount always fetches; stale flip covered by observer stale timer |
| 67 | useQuery › should fetch if initial data is set | CORE | test_B19_initialDataFillsEmptyQuery | initialData without staleTime still fetches |
| 68 | useQuery › should not fetch if initial data is set with a stale time | CORE | test_B19_initialDataFillsEmptyQuery | initialData with staleTime does not fetch |
| 69 | useQuery › should fetch if initial data updated at is older than stale time | CORE | test_B19_initialDataFillsEmptyQuery | initialDataUpdatedAt older than staleTime fetches |
| 70 | useQuery › should fetch if "initial data updated at" is exactly 0 | CORE | test_TQ_query_41_initialDataUpdatedAtZeroIsKept | initialDataUpdatedAt of 0 counts as old data |
| 71 | useQuery › should keep initial data when the query key changes | ADAPTER | test_RQ_useQuery_71_keepsInitialDataWhenTheQueryKeyChanges | key change by props shows new key's initialData function result |
| 72 | useQuery › should keep initialData visible alongside the error when a refetch fails | CORE | test_B06_errorWithAndWithoutData | failed refetch keeps initialData next to error |
| 73 | useQuery › should retry specified number of times | CORE | test_B07_retriesWithDelayThenSurfacesError | retry count honoured |
| 74 | useQuery › should not retry if retry function `false` | ADAPTER | test_RQ_useQuery_74_doesNotRetryIfRetryFunctionReturnsFalse | retry predicate false stops retrying; no dedicated core test, ported through view |
| 75 | useQuery › should extract retryDelay from error | ADAPTER | test_RQ_useQuery_75_extractsRetryDelayFromError | custom retryDelay reads the error; no dedicated core test, ported through view |
| 76 | useQuery › should continue retry after focus regain | CORE | test_TQ_query_4_retryContinuesAfterFocusReturns, test_W2_08_retriesPauseWhileUnfocused | retry pauses while unfocused, continues on focus |
| 77 | useQuery › should fetch on mount when a query was already created with setQueryData | CORE | test_B09_refetchOnMountRule, test_B25_setQueryDataWritesNow | query made by setQueryData is refetched on mount |
| 78 | useQuery › should refetch after focus regain | CORE | test_B10_refetchOnFocusAndReconnectForActiveQueries | focus regain refetches stale query |
| 79 | useQuery › should refetch if stale after a prefetch | CORE | test_B26_fetchPrefetchAndEnsure, test_B09_refetchOnMountRule | stale prefetched data refetched on mount |
| 80 | useQuery › should not refetch if not stale after a prefetch | CORE | test_B26_fetchPrefetchAndEnsure, test_B09_refetchOnMountRule | fresh prefetched data not refetched on mount |
| 81 | useQuery › should reset failureCount on successful fetch | ADAPTER | test_RQ_useQuery_81_resetsFailureCountOnSuccessfulFetch | view sees failureCount 2 during retries, then 0 and nil reason on success |
| 82 | useQuery › should use prefetched data for dependent query | ADAPTER | test_RQ_useQuery_82_usesPrefetchedDataForDependentQuery | prefetch, then enable by props: prefetched data shown, one refetch |
| 83 | useQuery › should support dependent queries via the enable config option | ADAPTER | test_RQ_useQuery_83_supportsDependentQueriesViaEnabled | enabled flipped by props: idle, fetching, idle with data |
| 84 | useQuery › should mark query as fetching, when using initialData | CORE | test_B19_initialDataFillsEmptyQuery | stale initialData still fetches; isFetching true first |
| 85 | useQuery › should initialize state properly, when initialData is falsy | ADAPTER | test_RQ_useQuery_85_initializesStateProperlyWhenInitialDataIsFalsy | initialData 0 is success data; no dedicated core test, ported through view |
| 86 | useQuery › should show the correct data when switching keys with initialData, placeholderData & staleTime | ADAPTER | test_RQ_useQuery_86_showsCorrectDataWhenSwitchingKeysWithInitialAndPlaceholderData | key switches with initialData function, keepPreviousData and staleTime show right todos |
| 87 | useQuery › should persist data when enabled is changed to false | ADAPTER | test_RQ_useQuery_87_persistsDataWhenEnabledChangesToFalse | enabled to false keeps data; disabled observer is not stale |
| 88 | useQuery › should support enabled:false in query object syntax | CORE | test_B11_disabledNeverFetchesButRefetchDoes | disabled query does not fetch |
| 89 | useQuery › should init to status:pending, fetchStatus:idle when enabled is false | ADAPTER | test_RQ_useQuery_89_initsToPendingIdleWhenDisabled | first frame of a disabled query is pending + idle |
| 90 | useQuery › should not schedule garbage collection, if gcTimeout is set to `Infinity` | CORE | test_TQ_queryClient_58_fetchQueryWithInfiniteGcTimeIsKept | infinite gcTime keeps the query |
| 91 | useQuery › should schedule garbage collection, if gcTimeout is not set to infinity | ADAPTER | test_RQ_useQuery_91_schedulesGarbageCollectionWhenGcTimeIsFinite | view removal starts gc; query removed only after 10 minute gcTime |
| 92 | useQuery › should not cause memo churn when data does not change | ADAPTER | test_RQ_useQuery_92_doesNotCauseMemoChurnWhenDataDoesNotChange | equal refetched data keeps the same instance across renders |
| 93 | useQuery › should update data upon interval changes | ADAPTER | test_RQ_useQuery_93_updatesDataUponIntervalChanges | refetchInterval changed by props; polling, then stops at interval 0 |
| 94 | useQuery › should refetch in an interval depending on function result | CORE | test_TQ_queryObserver_37_refetchIntervalFunction | interval function result controls polling |
| 95 | useQuery › should not interval fetch with a refetchInterval of 0 | CORE | test_B12_refetchIntervalPollsWhileObserved | interval 0 means no polling |
| 96 | useQuery › should accept an empty string as query key | CORE | test_B01_sameKeySharesOneEntry | empty string key works |
| 97 | useQuery › should accept an object as query key | CORE | test_B01_sameKeySharesOneEntry | dictionary key part works |
| 98 | useQuery › should refetch if any query instance becomes enabled | ADAPTER | test_RQ_useQuery_98_refetchesIfAnyQueryInstanceBecomesEnabled | two views, one enabled by props; one fetch |
| 99 | useQuery › should use placeholder data while the query loads | ADAPTER | test_RQ_useQuery_99_usesPlaceholderDataWhileTheQueryLoads | rendered sequence: placeholder, then real data |
| 100 | useQuery › should use placeholder data even for disabled queries | ADAPTER | test_RQ_useQuery_100_usesPlaceholderDataEvenForDisabledQueries | placeholder shown while enabled then disabled; started fetch still lands |
| 101 | useQuery › should run placeholder data through select | CORE | test_B20_placeholderDataIsShownButNotCached | placeholder passes through select |
| 102 | useQuery › should run placeholder data function result through select | CORE | test_TQ_queryObserver_50_placeholderFunctionGetsPreviousRawDataWithSelect | placeholder function result passes through select |
| 103 | useQuery › should only run select when dependencies change if memoized | MISSING | adapter: stable select identity / dependency key on @Query | @Query passes a new select each body update, so select reruns |
| 104 | useQuery › should always return the correct state from select | ADAPTER | test_RQ_useQuery_104_alwaysReturnsTheCorrectStateFromSelect | select changed by props shows right value; unrelated re-render keeps it |
| 105 | useQuery › should structurally share data in select | CORE | test_W2_13_structuralSharing | selected result keeps instance when equal |
| 106 | useQuery › should cancel the query function when there are no more subscriptions | ADAPTER | test_RQ_useQuery_106_cancelsTheQueryFunctionWhenNoSubscriptionsRemain | needs cancelOnUnsubscribe: true; view removal cancels running fn, query reverts |
| 107 | useQuery › should cancel the query if the signal was consumed and there are no more subscriptions | N/A | - | JS AbortSignal consumption detail; core cancel covered by test_TQ_query_43 |
| 108 | useQuery › should refetch when quickly switching to a failed query | ADAPTER | test_RQ_useQuery_108_refetchesWhenQuicklySwitchingToAFailedQuery | key 1, 2, 1 quickly; pending states then success for key 1 |
| 109 | useQuery › should update query state and refetch when reset with resetQueries | ADAPTER | test_RQ_useQuery_109_updatesStateAndRefetchesWhenResetWithResetQueries | view shows pending again, then new data after resetQueries |
| 110 | useQuery › should update query state and not refetch when resetting a disabled query with resetQueries | ADAPTER | test_RQ_useQuery_110_updatesStateWithoutRefetchWhenResettingADisabledQuery | disabled query in view returns to pending after reset; no refetch |
| 111 | useQuery › should only call the query hash function once each render | ADAPTER | test_RQ_useQuery_111_hashFunctionCalledOncePerRender | hash runs at most once per body evaluation (own-state redraws skip it) |
| 112 | useQuery › should hash query keys that contain bigints given a supported query hash function | CORE | test_W2_14_queryHashAndQueryKeyHashFn | custom queryKeyHashFn decides the cache hash; bigint is JS-only |
| 113 | useQuery › should refetch when changed enabled to true in error state | MISSING | core: key/enabled change fetch rule (shouldFetchOptionally) | core setOptions applies retryOnMount=false on enable; TanStack refetches |
| 114 | useQuery › should refetch when query key changed when previous status is error | ADAPTER | test_RQ_useQuery_114_refetchOnKeyChangeAfterError | key prop change from errored query fetches the new key |
| 115 | useQuery › should refetch when query key changed when switching between erroneous queries | MISSING | core: key/enabled change fetch rule (shouldFetchOptionally) | core setOptions applies retryOnMount=false on key change; TanStack refetches |
| 116 | useQuery › should have no error in pending state when refetching after error occurred | ADAPTER | test_RQ_useQuery_116_noErrorInPendingStateWhenRefetchingAfterError | refetch after error renders pending with no error, then success |
| 117 | useQuery › networkMode online › should not start fetching online queries if you are offline | ADAPTER | test_RQ_useQuery_117_onlineQueryDoesNotStartWhileOffline | view shows paused offline, then fetching, idle on reconnect |
| 118 | useQuery › networkMode online › should not refetch online queries if you are offline | ADAPTER | test_RQ_useQuery_118_onlineQueryDoesNotRefetchWhileOffline | invalidate offline renders paused with old data; reconnect fetches |
| 119 | useQuery › networkMode online › should not refetch online queries if you are offline and refocus | CORE | test_B18_offlinePausesAndResumesOnReconnect | focus while offline does not start a fetch |
| 120 | useQuery › networkMode online › should not refetch online queries while already paused | CORE | test_B18_offlinePausesAndResumesOnReconnect | paused query not restarted by another trigger |
| 121 | useQuery › networkMode online › should not refetch online queries while already paused if data is in the cache | CORE | test_B18_offlinePausesAndResumesOnReconnect | paused with cached data stays paused |
| 122 | useQuery › networkMode online › should not get online queries stuck in fetching state when pausing multiple times | CORE | test_B18_offlinePausesAndResumesOnReconnect | repeated offline/online toggles settle to idle |
| 123 | useQuery › networkMode online › should pause retries of online queries if you are offline | CORE | test_B18_offlinePausesAndResumesOnReconnect | retries pause offline, continue on reconnect |
| 124 | useQuery › networkMode online › should not fetch online queries if paused initial load and we go online after unmount | ADAPTER | test_RQ_useQuery_124_pausedInitialLoadNotFetchedAfterUnmount | needs cancelOnUnsubscribe opt-in (TanStack: signal consumed) |
| 125 | useQuery › networkMode online › should re-fetch online queries if paused and we go online even if already unmounted (because not cancelled) | ADAPTER | test_RQ_useQuery_125_pausedRefetchStillRunsOnlineAfterUnmount | view leaves while paused refetch; reconnect still fetches once |
| 126 | useQuery › networkMode online › should not fetch online queries if paused and we go online when cancelled and no refetchOnReconnect | CORE | test_B16_cancelRestoresPreviousState | cancelled paused query reverts and is not resumed |
| 127 | useQuery › networkMode online › should fetch online queries if paused and we go online even if already unmounted when refetch was not cancelled | ADAPTER | test_RQ_useQuery_127_uncancelledPausedRefetchRunsOnlineAfterUnmount | view leaves; uncancelled paused refetch resumes online |
| 128 | useQuery › networkMode always › should start fetching always queries even if you are offline | CORE | test_TQ_queryClient_129_networkModeAlwaysRefetchesOffline | always mode fetches offline |
| 129 | useQuery › networkMode always › should not pause retries of always queries | CORE | test_TQ_queryClient_129_networkModeAlwaysRefetchesOffline | always mode never pauses, retries included |
| 130 | useQuery › networkMode offlineFirst › should start fetching offlineFirst queries if you are offline, but pause retries | CORE | test_W2_07_offlineFirstRunsFirstAttemptThenPausesRetries | first attempt runs offline, retries pause |
| 131 | useQuery › subscribed › should be able to toggle subscribed | MISSING | core: `subscribed` option | no subscribed option in core or @Query |
| 132 | useQuery › subscribed › should not optimistically show fetching when unsubscribed | MISSING | core: `subscribed` option | needs subscribed=false observer mode |
| 133 | useQuery › subscribed › should not be attached to the query when subscribed is false | MISSING | core: `subscribed` option | needs subscribed=false observer mode |
| 134 | useQuery › subscribed › should not re-render when data is added to the cache when subscribed is false | MISSING | core: `subscribed` option | needs subscribed=false; would check no redraw |
| 135 | useQuery › should have status=error on mount when a query has failed | ADAPTER | test_RQ_useQuery_135_statusErrorOnMountWhenQueryHasFailed | first rendered state after failed fetch is error |
| 136 | useQuery › should respect updatedAt in setQueryData | MISSING | core: setQueryData `updatedAt` option | setQueryData has no public updatedAt parameter |
| 137 | useQuery › should increase errorUpdateCount on each fetch failure | ADAPTER | test_RQ_useQuery_137_errorUpdateCountIncreasesOnEachFailure | read from query state; QueryResult has no errorUpdateCount |
| 138 | useQuery › should use provided custom queryClient | MISSING | explicit `client:` parameter on @Query | @Query only reads the environment client |
| 139 | useQuery › should be notified of updates between create and subscribe | CORE | test_TQ_queryObserver_76_getOptimisticResultFollowsCacheChanges | @Query creates and subscribes in one update(); no gap to miss |
| 140 | useQuery › should reuse same data object reference when queryKey changes back to some cached data | ADAPTER | test_RQ_useQuery_140_reusesDataReferenceWhenKeyChangesBackToCachedData | key switch back renders the same selected object |
| 141 | useQuery › should reuse same data object reference when queryKey changes and placeholderData is present | ADAPTER | test_RQ_useQuery_141_reusesDataReferenceWithPlaceholderData | same with placeholderData; placeholder shown per new key |
| 142 | useQuery › should not cause an infinite render loop when using unstable callback ref | N/A | - | React callback-ref setState loop |
| 143 | useQuery › should keep the previous data when placeholderData is set and cache is used | ADAPTER | test_RQ_useQuery_143_keepsPreviousDataWithPlaceholderAndCache | keepPreviousData with cache: rendered sequence and isPlaceholderData |
| 144 | useQuery › should throw in case of bad arguments to enhance DevX | N/A | - | JS bad-argument check; typed API prevents it |
| 145 | useQuery › should respect skipToken and refetch when skipToken is taken away | ADAPTER | test_RQ_useQuery_145_fetchesWhenSkipTokenIsTakenAway | queryFn switched from .skip by props starts fetch |
| 146 | useQuery › should allow enabled: true and queryFn: skipToken | CORE | test_W2_03_skipToken | skip with enabled true stays pending/idle |
| 147 | useQuery › should return correct optimistic result when fetching after error | ADAPTER | test_RQ_useQuery_147_correctOptimisticResultWhenFetchingAfterError | remount after error: optimistic pending, then error; counts match |
| 148 | useQuery › should pick up an initialPromise | MISSING | `HydrationBoundary` + pending-query dehydration | needs dehydrated pending query promise |
| 149 | useQuery › should retry failed initialPromise on the client | MISSING | `HydrationBoundary` + pending-query dehydration | needs dehydrated pending query promise |
| 150 | useQuery › should console.error when there is no queryFn | CORE | test_TQ_utils_81_skipQueryFunctionGivesMissingQueryFnError | missing queryFn is a query error, not a console log |
| 151 | useQuery › should retry on mount when throwOnError returns false | CORE | test_W2_05_throwOnError | errored query refetches on mount when not thrown |
| 152 | useQuery › should retry on mount when throwOnError returns false for a falsy error | CORE | test_W2_05_throwOnError | falsy error is JS-specific; same rule |
| 153 | useQuery › should not retry on mount when throwOnError function returns true | N/A | - | error boundary prevents retry-on-mount |
| 154 | useQuery › should handle throwOnError function based on actual error state | N/A | - | throwOnError rendering into an error boundary |
| 155 | useQuery › should pass the query to retryOnMount callback | MISSING | core: `retryOnMount` function form | core retryOnMount is Bool only |
| 156 | useQuery › should not call retryOnMount callback when the query has data | MISSING | core: `retryOnMount` function form | core retryOnMount is Bool only |
| 157 | useQuery › should not fetch for the duration of the restoring period when isRestoring is true | ADAPTER | test_RQ_useQuery_157_noFetchWhileRestoring | client.isRestoring holds the fetch; fetches when restoring ends |
| 158 | useQuery › should not fetch the previous key when a hidden Activity with a changed key is revealed | N/A | - | React Activity |
| 159 | useQuery › should not loop when a query with select and keepPreviousData is disabled | ADAPTER | test_RQ_useQuery_159_noLoopWithSelectKeepPreviousDataAndDisabled | select + keepPreviousData + disabled settles without redraw loop |
| 160 | useQuery › should settle as placeholder data when select maps keepPreviousData to undefined | CORE | test_TQ_queryObserver_79_placeholderKeptWhenSelectMapsToNil | placeholder kept when select maps to nil |

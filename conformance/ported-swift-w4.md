# Swift port of TanStack tests (Wave 4)

One line per `queriesObserver` row (SPEC §14, W4-01…W4-04). Tests live in `swift/Tests/QueryNativeTests/TanStack/TQQueriesObserverTests.swift`; the W4 item tests are in `swift/Tests/QueryNativeTests/Wave4Tests.swift`. No other conformance file had a row blocked only by Wave 4 (streamedQuery #19, #21 stay SKIPPED for Wave 6).

Native difference used by every row: a `QueriesObserver` starts with each entry's optimistic result (`fetching` when subscribing will fetch), so TanStack's `idle → fetching` emissions are not counted. TanStack compares `combine` functions by reference; Swift compares `QueriesCombine` instances (rows #13, #21–#28).

queriesObserver #1 → test_TQ_queriesObserver_1_optimisticReadForAnotherListKeepsCurrentSnapshot
queriesObserver #2 → test_TQ_queriesObserver_2_returnsAllResults
queriesObserver #3 → test_TQ_queriesObserver_3_queriesReturnsCurrentQueries
queriesObserver #4 → test_TQ_queriesObserver_4_updatesWhenAQueryUpdates
queriesObserver #5 → test_TQ_queriesObserver_5_observersReturnsChildObservers
queriesObserver #6 → test_TQ_queriesObserver_6_updatesWhenAQueryIsRemoved
queriesObserver #7 → test_TQ_queriesObserver_7_updatesWhenAQueryChangedPosition
queriesObserver #8 → test_TQ_queriesObserver_8_doesNotUpdateWhenNothingChanged
queriesObserver #9 → test_TQ_queriesObserver_9_subscribeTriggersEveryFetch
queriesObserver #10 → test_TQ_queriesObserver_10_observerSurvivesWhileASubscriptionRemains (first handler sees no emission: results start optimistic)
queriesObserver #11 → test_TQ_queriesObserver_11_duplicateKeysInDifferentPositions
queriesObserver #12 → test_TQ_queriesObserver_12_notifiesWhenSetQueriesChangesResults
queriesObserver #13 → test_TQ_queriesObserver_13_addedQueriesRecomputeCombinedWithStableCombine
queriesObserver #14 → SKIPPED: needs suspense (not in v0.1, SPEC §17)
queriesObserver #15 → SKIPPED: needs suspense (not in v0.1, SPEC §17)
queriesObserver #16 → test_TQ_queriesObserver_16_throwOnErrorFailureNotifiesThoughCombinedUnchanged
queriesObserver #17 → test_TQ_queriesObserver_17_failureWithoutThrowOnErrorDoesNotNotify
queriesObserver #18 → test_TQ_queriesObserver_18_throwOnErrorFunctionTrueNotifies
queriesObserver #19 → test_TQ_queriesObserver_19_throwOnErrorFunctionFalseDoesNotNotify
queriesObserver #20 → test_TQ_queriesObserver_20_noNotificationWhileFailedThrowOnErrorQueryRefetches
queriesObserver #21 → test_TQ_queriesObserver_21_removedQueriesRecomputeCombinedWithStableCombine
queriesObserver #22 → test_TQ_queriesObserver_22_noStaleCombinedWhenQueryUpdatesBeforeSetQueries
queriesObserver #23 → test_TQ_queriesObserver_23_replacedQueriesSameLengthRecomputeCombined
queriesObserver #24 → test_TQ_queriesObserver_24_newCombineFunctionRecomputes
queriesObserver #25 → test_TQ_queriesObserver_25_combinedWithoutResultsUsesOptimisticResults
queriesObserver #26 → test_TQ_queriesObserver_26_notifyOnChangePropsEntryResultIsUsedDirectly (native analog: no tracking proxy; entry's notifyOnChangeProps filters notifications)
queriesObserver #27 → test_TQ_queriesObserver_27_cachedCombinedWhenNothingChanged
queriesObserver #28 → test_TQ_queriesObserver_28_falsyCombinedValuesAreCached (cases 0, -0.0, NaN, false, "", nil String?, nil Int?, Int64 0)
queriesObserver #29 → SKIPPED: no tracked-result proxy on native (SwiftUI Observation tracks reads; W3-14)
queriesObserver #30 → test_TQ_queriesObserver_30_queryAddedWhileSubscribedIsSubscribed
queriesObserver #31 → test_TQ_queriesObserver_31_movedOffQueryIsReleasedAfterRemoval (native analog of the WeakRef/gc check: weak reference becomes nil)

Totals: 31 rows; 28 ported (3 as native analogs), 3 skipped (#14, #15 suspense; #29 tracked proxy).

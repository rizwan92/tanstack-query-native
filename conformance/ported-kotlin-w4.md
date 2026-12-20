# Kotlin ports for Wave 4 (many queries, SPEC §14)

One line per row: `<file> #<row> → <test>` (in `kotlin/query-core/src/test/kotlin/querynative/TqQueriesObserverTest.kt`)
or `<file> #<row> → SKIPPED: <reason>`. The W4 items have their own tests in `Wave4Test.kt`.
These rows replace the Wave 4 SKIPPED lines in `ported-kotlin.md` (queriesObserver #1-#30).

queriesObserver #1 → TQ_queriesObserver_1_optimisticReadForAnotherListKeepsTheCurrentSnapshot
queriesObserver #2 → TQ_queriesObserver_2_resultHasEveryQuery
queriesObserver #3 → TQ_queriesObserver_3_getQueriesReturnsTheCurrentQueries
queriesObserver #4 → TQ_queriesObserver_4_updatesWhenAQueryUpdates
queriesObserver #5 → TQ_queriesObserver_5_getObserversReturnsTheChildObservers
queriesObserver #6 → TQ_queriesObserver_6_updatesWhenAQueryIsRemoved
queriesObserver #7 → TQ_queriesObserver_7_updatesWhenAQueryChangedPosition
queriesObserver #8 → TQ_queriesObserver_8_noUpdateWhenNothingChanged
queriesObserver #9 → TQ_queriesObserver_9_subscribeTriggersEveryFetch
queriesObserver #10 → TQ_queriesObserver_10_observerStaysWhileASubscriptionRemains
queriesObserver #11 → TQ_queriesObserver_11_duplicateKeysInDifferentPositions
queriesObserver #12 → TQ_queriesObserver_12_notifiesWhenResultsChangeWithoutStructuralChange
queriesObserver #13 → TQ_queriesObserver_13_addedQueriesRecomputeTheCombinedResult
queriesObserver #14 → SKIPPED: needs suspense, not in SPEC (§17)
queriesObserver #15 → SKIPPED: needs suspense, not in SPEC (§17)
queriesObserver #16 → TQ_queriesObserver_16_throwOnErrorFailureNotifiesWithAnUnchangedCombinedResult
queriesObserver #17 → TQ_queriesObserver_17_failureWithoutThrowOnErrorDoesNotNotify
queriesObserver #18 → TQ_queriesObserver_18_throwOnErrorFnReturningTrueNotifies
queriesObserver #19 → TQ_queriesObserver_19_throwOnErrorFnReturningFalseDoesNotNotify
queriesObserver #20 → TQ_queriesObserver_20_noNotificationWhileAFailedThrowOnErrorQueryRefetches
queriesObserver #21 → TQ_queriesObserver_21_removedQueriesRecomputeTheCombinedResult
queriesObserver #22 → TQ_queriesObserver_22_noStaleCombinedResultWhenAQueryUpdatesBeforeSetQueries
queriesObserver #23 → TQ_queriesObserver_23_replacedQueriesOfTheSameLengthRecomputeTheCombinedResult
queriesObserver #24 → TQ_queriesObserver_24_newCombineFunctionRecomputes
queriesObserver #25 → TQ_queriesObserver_25_combinedWithoutArgumentUsesTheOptimisticResults
queriesObserver #26 → SKIPPED: no tracked-result proxy (trackResult); Kotlin watches explicit notifyOnChangeProps (W3-14)
queriesObserver #27 → TQ_queriesObserver_27_combinedResultIsCachedWhenNothingChanged
queriesObserver #28 → TQ_queriesObserver_28_falsyCombinedResultsAreCached
queriesObserver #29 → SKIPPED: no tracked-result proxy (trackResult/trackProp); Kotlin watches explicit notifyOnChangeProps (W3-14)
queriesObserver #30 → TQ_queriesObserver_30_queryAddedWhileSubscribedIsSubscribed
queriesObserver #31 → TQ_queriesObserver_31_movedOffQueryIsNotKeptByTheObserver (native analog of the WeakRef/gc check)

Notes:
- #11: each position has its own observer and both key1 positions share one query and one fetch. The second key1
  position shows `fetching` as soon as it joins the running fetch; TanStack shows it `idle` until the fetch ends
  (one extra frame here).
- #13, #21-#25, #27, #28: `getOptimisticResult(queries, combine).combined(results)` stands in for TanStack's
  `[raw, getCombined]` tuple; #28 checks 0, -0.0, NaN, false, "", null and BigInteger.ZERO (undefined = null).

Totals: 27 ported, 4 skipped, 31 rows.

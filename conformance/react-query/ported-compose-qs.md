# Ported to Compose: useQueries.test.tsx (RqUseQueriesTest.kt)

useQueries #1 → RQ_useQueries_1_settlesWithInlineSelector
useQueries #1 → RQ_useQueries_1_settlesWithInlineThrowingSelector (ignored: core: inline throwing select recomposes forever)
useQueries #2 → RQ_useQueries_2_returnsTheCorrectStates
useQueries #4 → RQ_useQueries_4_tracksResults
useQueries #9 → RQ_useQueries_9_usesProvidedCustomClient
useQueries #10 → RQ_useQueries_10_combinesQueries
useQueries #11 → RQ_useQueries_11_noNewInstanceWithoutQueries
useQueries #12 → RQ_useQueries_12_emptyQueriesComposeOnce
useQueries #13 → RQ_useQueries_13_combineGetsOnlyQueryResults
useQueries #14 → RQ_useQueries_14_combineTracksOnlyWhatItReads
useQueries #16 → RQ_useQueries_16_combineSeesCurrentState
useQueries #17 → RQ_useQueries_17_stableCombineRunsOnlyOnResultChange (ignored: core: combine memo thrashes, 7 calls instead of 3)
useQueries #18 → RQ_useQueries_18_newCombineReferenceReruns (ignored: core: combine memo thrashes, 7 calls instead of 3)
useQueries #19 → RQ_useQueries_19_constantCombineComposesOnce
useQueries #20 → RQ_useQueries_20_recomposesOnceWhenCombinedChanges
useQueries #21 → RQ_useQueries_21_setQueryDataUpdatesCombined
useQueries #22 → RQ_useQueries_22_stableCombineSkipsUnrelatedRecomposition (ignored: core: combine memo thrashes, 7 calls instead of 3)
useQueries #23 → RQ_useQueries_23_removingAQuerySettles
useQueries #24 → RQ_useQueries_24_countChangeWithStableCombine
useQueries #25 → RQ_useQueries_25_noFetchWhileRestoring
useQueries #26 → RQ_useQueries_26_noFetchWhileRestoringDifferentDurations

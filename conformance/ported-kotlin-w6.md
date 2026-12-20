# Kotlin ports of TanStack streamedQuery rows (Wave 6)

One line per row: `streamedQuery #<row> → <test>` (in `kotlin/query-core/src/test/kotlin/querynative/TqStreamedQueryTest.kt`)
or `streamedQuery #<row> → SKIPPED: <reason>`. The SPEC §16 items have their own tests in `Wave6Test.kt`
(`W6_01`…`W6_04`). The stream is a Kotlin `Flow`; a JS stream that "consumes the signal" maps to
`cancelOnUnsubscribe = true` (D20), and one that ignores it maps to the default.

streamedQuery #1 → TQ_streamedQuery_1_streamsDataFromAFlow
streamedQuery #2 → TQ_streamedQuery_2_listChunksAreKeptAsItems
streamedQuery #3 → TQ_streamedQuery_3_emptyStreamEndsWithAnEmptyList
streamedQuery #4 → TQ_streamedQuery_4_resetIsTheDefaultOnRefetch
streamedQuery #5 → TQ_streamedQuery_5_appendKeepsOldDataAndAddsChunks
streamedQuery #6 → TQ_streamedQuery_6_replaceKeepsOldDataUntilTheStreamEnds
streamedQuery #7 → TQ_streamedQuery_7_refetchCancelsTheRunningStream
streamedQuery #8 → TQ_streamedQuery_8_cancelOnUnsubscribeStopsTheStream
streamedQuery #9 → TQ_streamedQuery_9_streamContinuesAfterUnsubscribeByDefault
streamedQuery #10 → TQ_streamedQuery_10a_cancelStopsAppendWrites, TQ_streamedQuery_10b_cancelStopsReplaceWrites (without the pass-through `persister`; re-run with it: needs Wave 5 persister)
streamedQuery #11 → TQ_streamedQuery_11_nonStreamedReplacementSurvivesTheOldStream
streamedQuery #12 → TQ_streamedQuery_12_newStreamSurvivesTheOldStream
streamedQuery #13 → TQ_streamedQuery_13_chunkQueuedJustBeforeCancelIsIgnored
streamedQuery #14 → TQ_streamedQuery_14_noStreamStartsAfterCancelDuringADelayedQueryFn (case `queryFn`); case `persister` → SKIPPED: needs Wave 5 persister
streamedQuery #15 → SKIPPED: N/A, JS lazy AbortSignal getter
streamedQuery #16 → TQ_streamedQuery_16_customReducer
streamedQuery #17 → TQ_streamedQuery_17_customReducerWithInitialValue
streamedQuery #18 → SKIPPED: N/A, query data is non-null in Kotlin (`TData : Any`), so a reducer cannot return null
streamedQuery #19 → TQ_streamedQuery_19_resetRefetchErrorKeepsInitialData
streamedQuery #20 → TQ_streamedQuery_20_fetchAfterAnInitialErrorResetsInResetMode
streamedQuery #21 → TQ_streamedQuery_21_resetGoesBackToInitialDataAfterAnInitialError
streamedQuery #22 → TQ_streamedQuery_22_replaceCallsTheReducerOncePerChunk

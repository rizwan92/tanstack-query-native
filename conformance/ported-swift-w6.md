# Swift port of TanStack tests (Wave 6: streamed queries)

One line per row of `conformance/tanstack/streamedQuery.md`. Row tests live in
`swift/Tests/QueryNativeTests/TanStack/TQStreamedQueryTests.swift`; the SPEC §16 item tests (`test_W6_xx_…`) are in
`swift/Tests/QueryNativeTests/Wave6Tests.swift`.

Mapping notes:
- TanStack aborts a stream only when the stream reads `context.signal`. Swift task cancellation always reaches the
  stream, so "the stream ignores the signal" is ported as a stream whose clock sleeps ignore cancellation.
- "Abort when unsubscribed" is opt-in on native: `cancelOnUnsubscribe: true` (D20).

streamedQuery #1 → test_TQ_streamedQuery_1_streamsDataFromAnAsyncSequence
streamedQuery #2 → test_TQ_streamedQuery_2_arrayChunksAreKeptAsItems
streamedQuery #3 → test_TQ_streamedQuery_3_emptyStreamEndsWithEmptyList
streamedQuery #4 → test_TQ_streamedQuery_4_resetOnRefetch
streamedQuery #5 → test_TQ_streamedQuery_5_refetchModeAppend
streamedQuery #6 → test_TQ_streamedQuery_6_refetchModeReplace
streamedQuery #7 → test_TQ_streamedQuery_7_refetchCancelsRunningStream
streamedQuery #8 → test_TQ_streamedQuery_8_cancelOnUnsubscribeStopsStream (with `cancelOnUnsubscribe: true`, D20)
streamedQuery #9 → test_TQ_streamedQuery_9_streamContinuesAfterUnsubscribeByDefault
streamedQuery #10 (append) → test_TQ_streamedQuery_10_explicitCancelStopsAppendWritesWhenStreamIgnoresCancellation (pass-through persister left out: it changes nothing)
streamedQuery #10 (replace) → test_TQ_streamedQuery_10_explicitCancelStopsReplaceWritesWhenStreamIgnoresCancellation (pass-through persister left out: it changes nothing)
streamedQuery #11 → test_TQ_streamedQuery_11_nonStreamedReplacementSurvivesOldStream
streamedQuery #12 → test_TQ_streamedQuery_12_newStreamSurvivesOldStream
streamedQuery #13 → test_TQ_streamedQuery_13_chunkQueuedJustBeforeCancellationIsIgnored
streamedQuery #14 (queryFn) → test_TQ_streamedQuery_14_noStreamStartsAfterCancellationDuringDelayedQueryFn
streamedQuery #14 (persister) → SKIPPED: needs Wave 5 persister
streamedQuery #15 → N/A: JS lazy AbortSignal getter
streamedQuery #16 → test_TQ_streamedQuery_16_customReducer
streamedQuery #17 → test_TQ_streamedQuery_17_customReducerWithInitialValue
streamedQuery #18 → test_TQ_streamedQuery_18_reducerMayReturnNil
streamedQuery #19 → test_TQ_streamedQuery_19_resetRefetchErrorKeepsInitialData
streamedQuery #20 → test_TQ_streamedQuery_20_fetchAfterInitialErrorIsResetRefetch
streamedQuery #21 → test_TQ_streamedQuery_21_resetToInitialDataOnRefetchAfterInitialError
streamedQuery #22 → test_TQ_streamedQuery_22_replaceDoesNotCallReducerTwice

## SPEC §16 item tests

W6-01 → test_W6_01_dataWrittenPerChunkAndStreamErrorIsQueryError, test_W6_01_fetchQueryReturnsTheCollectedData
W6-02 → test_W6_02_reducerFoldsChunksFromInitialValue, test_W6_02_throwingReducerFailsTheFetch
W6-03 → test_W6_03_replaceKeepsOldDataWhenTheNewStreamFails, test_W6_03_appendBuildsOnSetQueryData
W6-04 → test_W6_04_cancelStopsCollectingAndKeepsCollectedData, test_W6_04_cancelOnUnsubscribeStopsTheStream,
test_W6_04_streamKeepsRunningAfterUnsubscribeByDefault, test_W6_04_refetchWithoutCancelJoinsTheRunningStream

# Kotlin ports for Wave 5 (persistence)

One line per row: `<file> #<row> → <test>` or `<file> #<row> → N/A: <reason>`. Hydration rows are in
`kotlin/query-core/src/test/kotlin/querynative/TqHydrationTest.kt`; the other rows Wave 5 unblocked are in
`TqWave5RowsTest.kt`. The SPEC §15 items (W5-01…W5-06) have their own tests in `Wave5Test.kt`.
TanStack's `JSON.stringify`/`JSON.parse` round trip is `JsonDehydratedStateCodec` in these ports.

## hydration.test.tsx (46 rows: 30 ported, 16 N/A)

hydration #1 → TQ_hydration_1_dehydrateQueryCopiesTheStateWithATimestamp
hydration #2 → TQ_hydration_2_dehydrateQuerySerializesTheData
hydration #3 → N/A: W5-07, error redaction of streamed promises (JS promise streaming)
hydration #4 → TQ_hydration_4_serializableValuesSurviveARoundTrip (Kotlin data is never null, so the `null` value case is left out)
hydration #5 → TQ_hydration_5_shouldDehydrateQueryFalseLeavesQueriesOut
hydration #6 → TQ_hydration_6_hydratedQueryUsesTheGcTimeOfTheNewClient
hydration #7 → TQ_hydration_7_hydrateDefaultOptionsReachHydratedQueries
hydration #8 → TQ_hydration_8_clientDehydrateAndHydrateDefaultsAreUsed
hydration #9 → TQ_hydration_9_clientMutationDehydrateAndHydrateDefaultsAreUsed
hydration #10 → TQ_hydration_10_complexKeysSurviveARoundTrip
hydration #11 → TQ_hydration_11_onlySuccessfulQueriesAreDehydratedByDefault
hydration #12 → TQ_hydration_12_shouldDehydrateQueryFiltersQueries
hydration #13 → TQ_hydration_13_olderHydratedDataDoesNotOverwriteTheCache
hydration #14 → TQ_hydration_14_newerHydratedDataOverwritesTheCache
hydration #15 → TQ_hydration_15_pausedMutationIsDehydratedAndContinuesAfterHydration
hydration #16 → TQ_hydration_16_shouldDehydrateMutationFalseLeavesMutationsOut
hydration #17 → TQ_hydration_17_aMutationBetweenRetriesIsNotPausedSoNotDehydrated
hydration #18 → TQ_hydration_18_emptyOrMissingPartsAreAccepted
hydration #19 → TQ_hydration_19_aFetchingQueryIsHydratedIdle
hydration #20 → TQ_hydration_20_queryMetaSurvivesARoundTrip (was SKIPPED in Wave 2)
hydration #21 → TQ_hydration_21_mutationMetaSurvivesARoundTrip (was SKIPPED in Wave 2)
hydration #22 → TQ_hydration_22_hydratingIntoARunningQueryKeepsItsFetchStatus
hydration #23 → TQ_hydration_23_mutationScopeSurvivesARoundTrip
hydration #24 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #25 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #26 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #27 → TQ_hydration_27_serializeAndDeserializeDataFromClientDefaults
hydration #28 → TQ_hydration_28_newerHydratedDataOverwritesWithDeserializeData
hydration #29 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #30 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #31 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #32 → N/A: W5-07, error redaction of streamed promises (JS promise streaming)
hydration #33 → N/A: W5-07, error redaction of streamed promises (JS promise streaming)
hydration #34 → N/A: W5-07, error redaction of streamed promises (JS promise streaming)
hydration #35 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #36 → TQ_hydration_36_infiniteQueryTypeIsDehydratedAndDataKept
hydration #37 → TQ_hydration_37_hydratedInfiniteQueryFetchesPagesAgain
hydration #38 → TQ_hydration_38_hydratedQueryIsInfinite
hydration #39 → TQ_hydration_39_refetchAfterHydrationKeepsThePagesStructure
hydration #40 → TQ_hydration_40_plainOptionsLaterDoNotMakeItAPlainQuery
hydration #41 → TQ_hydration_41_refetchAfterHydrationReloadsEveryPage
hydration #42 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #43 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #44 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #45 → N/A: W5-07, promises of pending queries (JS promise streaming)
hydration #46 → N/A: W5-07, promises of pending queries (JS promise streaming)

## Other rows Wave 5 unblocked

mutation #5 → TQ_mutation_5_restoredMutationResumesWithoutOnMutate
mutation #34 → TQ_mutation_34_restoredPausedMutationContinues (TanStack `continue()` is `Mutation.resume()`)
query #15 → TQ_query_15_resetOfAHydratedQueryClearsItsData
query #49 → TQ_query_49_persisterReplacesTheQueryFunctionResult
queryClient #11 → TQ_queryClient_11_persisterDefaultsNetworkModeToOfflineFirst
queryClient #13 → TQ_queryClient_13_explicitNetworkModeWinsOverThePersisterDefault
queryClient #155 → TQ_queryClient_155_restoredMutationResumesWhenComingOnline (DIFFERS: Kotlin mutation defaults have no `mutationFn`, so the function comes from `setMutationDefaults` by key)
infiniteQueryBehavior #10 → TQ_infiniteQueryBehavior_10_persisterRunsOncePerInfiniteFetch
queryObserver #73 → TQ_queryObserver_73_optimisticResultIsIdleWhileRestoring (TanStack `_optimisticResults: 'isRestoring'` is `QueryClient.isRestoring`)

## initialPromise rows (W5-07)

retryer #14 → N/A: W5-07, `initialPromise` is a JS promise of a pending query
utils #79 → N/A: W5-07, `initialPromise` is a JS promise of a pending query
utils #80 → N/A: W5-07, `initialPromise` is a JS promise of a pending query

# Swift port of TanStack tests (Wave 5: persistence)

One line per TanStack row that needed SPEC §15 (W5-01 … W5-07). Tests live in
`swift/Tests/QueryNativeTests/TanStack/TQHydrationTests.swift` (hydration rows) and
`swift/Tests/QueryNativeTests/TanStack/TQPersistWave5Tests.swift` (the other rows). The W5 item tests are in
`swift/Tests/QueryNativeTests/Wave5Tests.swift`.

Where TanStack does `JSON.parse(JSON.stringify(dehydrated))`, the Swift test goes through
`JSONDehydratedStateCodec` (each key's data type is registered).

## hydration.test.tsx (30 FEATURE rows, all ported)

hydration #1 → test_TQ_hydration_1_dehydrateQueryWithoutCallbacks
hydration #2 → test_TQ_hydration_2_dehydrateQuerySerializesData
hydration #4 → test_TQ_hydration_4_serializableValuesRoundTrip (no `null` data: nil is never data, D30; the mixed array is `[String]`)
hydration #5 → test_TQ_hydration_5_shouldDehydrateQueryFalseExcludesQueries
hydration #6 → test_TQ_hydration_6_hydratedQueryUsesNewClientGcTime
hydration #7 → test_TQ_hydration_7_hydrateDefaultOptionsApplyToQueries
hydration #8 → test_TQ_hydration_8_clientDehydrateAndHydrateDefaults (the restored error is a `PersistedError` with the original description)
hydration #9 → test_TQ_hydration_9_clientMutationDehydrateAndHydrateDefaults
hydration #10 → test_TQ_hydration_10_complexKeysRoundTrip
hydration #11 → test_TQ_hydration_11_onlySuccessfulQueriesByDefault
hydration #12 → test_TQ_hydration_12_shouldDehydrateQueryFilters
hydration #13 → test_TQ_hydration_13_olderHydratedQueryDoesNotOverwrite
hydration #14 → test_TQ_hydration_14_newerHydratedQueryOverwrites
hydration #15 → test_TQ_hydration_15_pausedMutationContinuesAfterHydration (hooks checked through the mutation cache callbacks: `MutationDefaults` holds no hooks on Swift)
hydration #16 → test_TQ_hydration_16_shouldDehydrateMutationFalseExcludesMutations
hydration #17 → test_TQ_hydration_17_mutationBetweenRetriesIsNotDehydrated
hydration #18 → test_TQ_hydration_18_emptyStatesHydrate
hydration #19 → test_TQ_hydration_19_hydratedRunningQueryIsIdle
hydration #20 → test_TQ_hydration_20_queryMetaRoundTrip
hydration #21 → test_TQ_hydration_21_mutationMetaRoundTrip
hydration #22 → test_TQ_hydration_22_hydratingExistingQueryKeepsFetchStatus
hydration #23 → test_TQ_hydration_23_mutationScopeRoundTrip
hydration #27 → test_TQ_hydration_27_transformsResolvedQueryData
hydration #28 → test_TQ_hydration_28_newerTransformedQueryOverwrites
hydration #36 → test_TQ_hydration_36_infiniteQueryTypeIsDehydrated
hydration #37 → test_TQ_hydration_37_hydratedInfiniteQueryRefetchesPages
hydration #38 → test_TQ_hydration_38_infiniteTypeSurvivesRoundTrip
hydration #39 → test_TQ_hydration_39_refetchAfterHydrationKeepsPagesStructure
hydration #40 → test_TQ_hydration_40_infiniteTypeKeptAfterSetOptions
hydration #41 → test_TQ_hydration_41_refetchAfterHydrationRestoresAllPages

N/A (W5-07, promises of pending queries and their error redaction): hydration #3, #24, #25, #26, #29, #30,
#31, #32, #33, #34, #35, #42, #43, #44, #45, #46.

## Other rows that only Wave 5 blocked

mutation #5 → test_TQ_mutation_5_restoredMutationResumes (hooks on the options: `MutationDefaults` holds no hooks on Swift)
mutation #34 → test_TQ_mutation_34_restoredPausedMutationContinues
query #15 → test_TQ_query_15_hydratedQueryResetsToDefaultState
query #49 → test_TQ_query_49_persisterProvidesData
queryClient #11 → test_TQ_queryClient_11_persisterDefaultsNetworkModeToOfflineFirst
queryClient #13 → test_TQ_queryClient_13_explicitNetworkModeWinsOverPersister
queryClient #155 → test_TQ_queryClient_155_restoredPausedMutationResumesOnReconnect
infiniteQueryBehavior #10 → test_TQ_infiniteQueryBehavior_10_persisterWrapsInfiniteFetch
queryObserver #73 → test_TQ_queryObserver_73_fetchStatusIdleWhileRestoring (`client.isRestoring` replaces `_optimisticResults: 'isRestoring'`)

N/A (W5-07, `initialPromise` is a JS promise handed to the retryer): retryer #14, utils #79, utils #80.

Still blocked by Wave 6 (they also use a persister, but test `streamedQuery`): streamedQuery #10, #14.

## W5 item tests

W5-01 → test_W5_01_dehydrateDefaultsAndOptions
W5-02 → test_W5_02_hydrateRules, test_W5_02_queryWithoutDataIsRetypedOnFirstBuild, test_W5_02_infiniteQueryStaysInfiniteAndRefetchesAllPages
W5-03 → test_W5_03_hydratedPausedMutationRunsWithDefaultsFunction
W5-04 → test_W5_04_persisterWrapsQueryFunction
W5-05 → test_W5_05_isRestoringHoldsFetchesUntilRestored
W5-06 → test_W5_06_persistQueryClientRestoresThenSavesThrottled, test_W5_06_maxAgeAndBusterDiscardSnapshot, test_W5_06_filePersisterRoundTrip, test_W5_06_codecSkipsUnregisteredAndKeepsErrorsAsText
W5-07 → N/A on native (no test)

Totals: 39 TanStack rows ported (30 hydration + 9 others), 19 rows N/A (16 hydration + 3 initialPromise),
11 W5 tests. Swift suite: 500 tests.

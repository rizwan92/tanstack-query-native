# QueryClientProvider.test.tsx

Source: `QueryClientProvider.test.tsx` @ TanStack Query commit `40991b1`. Total 4 tests: ADAPTER 3, CORE 0, N/A 1, MISSING 0.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | QueryClientProvider › should set a specific cache for all queries to use | ADAPTER | test_RQ_QueryClientProvider_1_usesTheProvidedClientsCache | `@Query` uses the `.queryClient` client's cache |
| 2 | QueryClientProvider › should allow multiple caches to be partitioned | ADAPTER | test_RQ_QueryClientProvider_2_partitionsCachesPerProvider | two sibling `.queryClient` subtrees keep separate caches |
| 3 | QueryClientProvider › should use defaultOptions for queries when they don't provide their own config | ADAPTER | test_RQ_QueryClientProvider_3_appliesClientDefaultOptions | client default gcTime applies to the view's query |
| 4 | QueryClientProvider › useQueryClient › should throw an error if no query client has been set | N/A | - | a missing client is a `preconditionFailure` (crash), not a catchable throw; not testable in-process |

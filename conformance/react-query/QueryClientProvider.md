# QueryClientProvider.test.tsx

Source: `QueryClientProvider.test.tsx` @ TanStack Query commit `40991b1`. Total 4 tests: ADAPTER 4, CORE 0, N/A 0, MISSING 0.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | QueryClientProvider › should set a specific cache for all queries to use | ADAPTER | - | rememberQuery uses the provided client's cache |
| 2 | QueryClientProvider › should allow multiple caches to be partitioned | ADAPTER | - | two sibling providers keep queries in separate caches |
| 3 | QueryClientProvider › should use defaultOptions for queries when they don't provide their own config | ADAPTER | W3 defaultQueryOptions | hook must apply client default options from the provider |
| 4 | QueryClientProvider › useQueryClient › should throw an error if no query client has been set | ADAPTER | - | SwiftUI differs: environment client is optional; define the missing-client failure |

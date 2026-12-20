# useSuspenseQuery.test.tsx

Source: `useSuspenseQuery.test.tsx` @ TanStack Query commit `40991b1`. Total 24 tests: ADAPTER 0, CORE 0, N/A 24, MISSING 0.

| # | title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | useSuspenseQuery › should render the correct amount of times in Suspense mode | N/A | - | Suspense |
| 2 | useSuspenseQuery › should return the correct states for a successful infinite query | N/A | - | Suspense |
| 3 | useSuspenseQuery › should not call the queryFn twice when used in Suspense mode | N/A | - | Suspense |
| 4 | useSuspenseQuery › should remove query instance when component unmounted | N/A | - | Suspense |
| 5 | useSuspenseQuery › should reset error state if new component instances are mounted | N/A | - | Suspense |
| 6 | useSuspenseQuery › should retry fetch if the reset error boundary has been reset | N/A | - | Suspense and error boundary |
| 7 | useSuspenseQuery › should set staleTime when having passed a function | N/A | - | Suspense |
| 8 | useSuspenseQuery › should suspend when switching to a new query | N/A | - | Suspense |
| 9 | useSuspenseQuery › should retry fetch if the reset error boundary has been reset with global hook | N/A | - | Suspense and error boundary |
| 10 | useSuspenseQuery › should throw errors to the error boundary by default | N/A | - | Suspense and error boundary |
| 11 | useSuspenseQuery › should throw select errors to the error boundary by default | N/A | - | Suspense and error boundary |
| 12 | useSuspenseQuery › should error caught in error boundary without infinite loop | N/A | - | Suspense and error boundary |
| 13 | useSuspenseQuery › should error caught in error boundary without infinite loop when query keys changed | N/A | - | Suspense and error boundary |
| 14 | useSuspenseQuery › should render the correct amount of times in Suspense mode when gcTime is set to 0 | N/A | - | Suspense |
| 15 | useSuspenseQuery › should not throw background errors to the error boundary | N/A | - | Suspense and error boundary |
| 16 | useSuspenseQuery › should still suspense if queryClient has placeholderData config | N/A | - | Suspense |
| 17 | useSuspenseQuery › should log an error when skipToken is passed as queryFn | N/A | - | Suspense |
| 18 | useSuspenseQuery › should properly refresh data when refetchInterval is set | N/A | - | Suspense |
| 19 | useSuspenseQuery › should log an error when skipToken is used in development environment | N/A | - | Suspense |
| 20 | useSuspenseQuery › should not log an error when skipToken is used in production environment | N/A | - | Suspense |
| 21 | useSuspenseQuery › should release suspense when setQueryData is called while fetch is in-flight | N/A | - | Suspense |
| 22 | useSuspenseQuery › should release suspense when streamedQuery receives first chunk | N/A | - | Suspense |
| 23 | useSuspenseQuery › should release suspense when setQueryData is called before component mounts | N/A | - | Suspense |
| 24 | useSuspenseQuery › should NOT release suspense when setQueryData is called with undefined | N/A | - | Suspense |

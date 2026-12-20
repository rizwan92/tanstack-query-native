# streamedQuery.test.tsx

Source: `streamedQuery.test.tsx` @ TanStack Query commit `40991b1632e48d50b43c0016fdf4253bd78bc62e`. Total 22 tests: COVERED 0, PORT 0, FEATURE 21, N/A 1, DIFFERS 0.

| # | describe › test title | Class | Ref | Note (≤15 words) |
|---|---|---|---|---|
| 1 | streamedQuery › should stream data from an AsyncIterable | FEATURE | streamedQuery | stream chunks appended as data grows |
| 2 | streamedQuery › should allow Arrays to be returned from the stream | FEATURE | streamedQuery | array chunks kept as items |
| 3 | streamedQuery › should handle empty streams | FEATURE | streamedQuery | empty stream ends success with empty list |
| 4 | streamedQuery › should replace on refetch | FEATURE | streamedQuery | default refetch resets data to pending |
| 5 | streamedQuery › should support refetchMode append | FEATURE | streamedQuery | refetchMode append keeps old data and appends |
| 6 | streamedQuery › should support refetchMode replace | FEATURE | streamedQuery | refetchMode replace keeps old data until new stream ends |
| 7 | streamedQuery › should abort ongoing stream when refetch happens | FEATURE | streamedQuery | refetch cancels running stream (needs B17) |
| 8 | streamedQuery › should abort when unsubscribed | FEATURE | streamedQuery | unsubscribe cancels stream; ours never cancels on leave (B15) |
| 9 | streamedQuery › should not abort when signal not consumed | FEATURE | streamedQuery | stream not cancelled when signal unused |
| 10 | streamedQuery › should stop %s writes after explicit cancellation when the stream ignores the signal | FEATURE | streamedQuery, persister | cancelQueries stops writes; cases append, replace |
| 11 | streamedQuery › should preserve a non-streamed replacement when the old stream ignores the signal | FEATURE | streamedQuery | non-streamed replacement survives old stream |
| 12 | streamedQuery › should preserve the new stream when the old stream ignores the signal | FEATURE | streamedQuery | new stream survives old stream |
| 13 | streamedQuery › should ignore a chunk queued just before cancellation | FEATURE | streamedQuery | chunk arriving just before cancel is ignored |
| 14 | streamedQuery › should not start a stream after cancellation during a delayed %s | FEATURE | streamedQuery, persister | no stream starts after cancel during delay; cases queryFn, persister |
| 15 | streamedQuery › should keep a custom signal getter lazy | N/A | - | JS lazy AbortSignal getter |
| 16 | streamedQuery › should support custom reducer | FEATURE | streamedQuery | custom reducer |
| 17 | streamedQuery › should support custom reducer with initialValue | FEATURE | streamedQuery | custom reducer with initialValue |
| 18 | streamedQuery › should preserve null returned by a custom reducer | FEATURE | streamedQuery | reducer may return null |
| 19 | streamedQuery › should keep error state on reset refetch when initialData is defined | FEATURE | streamedQuery | reset refetch error keeps initialData |
| 20 | streamedQuery › should treat a fetch after an initial error as a refetch for reset mode | FEATURE | streamedQuery | fetch after initial error counts as refetch |
| 21 | streamedQuery › should reset to initialData on refetch after an initial error | FEATURE | streamedQuery | reset to initialData after error |
| 22 | streamedQuery › should not call reducer twice when refetchMode is replace | FEATURE | streamedQuery | reducer not called twice in replace mode |

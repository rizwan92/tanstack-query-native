# queryCache.test.tsx — TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e

Tests: 16 | COVERED 1 | PORT 1 | FEATURE 12 | N/A 1 | DIFFERS 1

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | subscribe › should pass the correct query | FEATURE | queryCache.subscribe events | Listener gets added event with query |
| 2 | subscribe › should notify listeners when new query is added | FEATURE | queryCache.subscribe events | added event on first fetch |
| 3 | subscribe › should notify query cache when a query becomes stale | FEATURE | queryCache.subscribe events | Ordered added/observer/updated events |
| 4 | subscribe › should include the queryCache and query when notifying listeners | FEATURE | queryCache.subscribe events | added event carries query |
| 5 | subscribe › should notify subscribers when new query with initialData is added | FEATURE | queryCache.subscribe events | added event with initialData |
| 6 | subscribe › should be able to limit cache size | FEATURE | queryCache.subscribe events, QueryCache.remove | Listener evicts inactive queries on add |
| 7 | find › should filter correctly with find | FEATURE | QueryCache.find | Single-match lookup returning the query |
| 8 | find › should filter correctly with find when exact is set to false | FEATURE | QueryCache.find | Prefix match lookup |
| 9 | findAll › should filter correctly | DIFFERS | B31 | Partial map-part match ([{b}] matches [{a,b}]) unsupported; rest PORT |
| 10 | findAll › should return all the queries when no filters are defined | COVERED | B31 | No filter returns all |
| 11 | QueryCacheConfig error callbacks › should call onError and onSettled when a query errors | FEATURE | QueryCache global callbacks | Cache-level onError/onSettled |
| 12 | QueryCacheConfig success callbacks › should call onSuccess and onSettled when a query is successful | FEATURE | QueryCache global callbacks | Cache-level onSuccess/onSettled |
| 13 | build › should compute queryHash from queryKey when queryHash is not provided | FEATURE | queryHash | Stable string hash of key |
| 14 | build › should use provided queryHash instead of computing it | FEATURE | queryHash | Custom hash overrides default |
| 15 | QueryCache.remove › should be a no-op if the query is no longer the cached instance | PORT | B29 | Old query's removal must not drop replacement |
| 16 | QueryCache.add › should not try to add a query already added to the cache | N/A | - | Internal QueryCache.add on a cloned JS object |

# utils.test.tsx (88 tests)

Source: `utils.test.tsx` at TanStack Query commit 40991b1632e48d50b43c0016fdf4253bd78bc62e. Counts: COVERED 10, PORT 11, FEATURE 17, N/A 47, DIFFERS 3.

| # | describe › test title | Class | Ref | Note |
|---|---|---|---|---|
| 1 | core/utils › hashQueryKeyByOptions › should use custom hash function when provided in options | FEATURE | custom queryKeyHashFn | Custom key hash function option used instead of default |
| 2 | core/utils › hashQueryKeyByOptions › should use default hash function when no options provided | N/A | - | Default hash path; no hash strings, keys compare structurally |
| 3 | core/utils › shallowEqualObjects › should return `true` for shallow equal objects | N/A | - | JS shallowEqual helper; language equality and D02 cover it |
| 4 | core/utils › shallowEqualObjects › should return `true` when comparing an object with inherited properties to itself | N/A | - | JS inherited-property shallowEqual |
| 5 | core/utils › shallowEqualObjects › should ignore inherited properties when comparing equal own properties | N/A | - | JS inherited-property shallowEqual |
| 6 | core/utils › shallowEqualObjects › should return `false` for non shallow equal objects | N/A | - | JS shallowEqual helper |
| 7 | core/utils › shallowEqualObjects › should return `false` if lengths are not equal | N/A | - | JS shallowEqual helper |
| 8 | core/utils › shallowEqualObjects › should return false if b is undefined | N/A | - | JS shallowEqual helper |
| 9 | core/utils › shallowEqualObjects › should return `false` for same-length objects with different keys | N/A | - | JS shallowEqual helper |
| 10 | core/utils › isPlainObject › should return `true` for a plain object | N/A | - | JS isPlainObject check |
| 11 | core/utils › isPlainObject › should return `true` for a plain object with an own null constructor property | N/A | - | JS isPlainObject check |
| 12 | core/utils › isPlainObject › should return `false` for an array | N/A | - | JS isPlainObject check |
| 13 | core/utils › isPlainObject › should return `false` for null | N/A | - | JS isPlainObject check |
| 14 | core/utils › isPlainObject › should return `false` for undefined | N/A | - | JS isPlainObject check |
| 15 | core/utils › isPlainObject › should return `true` for object with an undefined constructor | N/A | - | JS isPlainObject check |
| 16 | core/utils › isPlainObject › should return `false` if constructor does not have an Object-specific method | N/A | - | JS isPlainObject check |
| 17 | core/utils › isPlainObject › should return `false` if the object has a modified prototype | N/A | - | JS prototype check |
| 18 | core/utils › isPlainObject › should return `false` for object with custom prototype | N/A | - | JS prototype check |
| 19 | core/utils › isPlainArray › should return `true` for plain arrays | N/A | - | JS isPlainArray check |
| 20 | core/utils › isPlainArray › should return `false` for non plain arrays | N/A | - | JS isPlainArray check |
| 21 | core/utils › partialMatchKey › should return `true` if a includes b | DIFFERS | §2 | TanStack deep-partial: filter map is a subset of key map/array; ours exact per part |
| 22 | core/utils › partialMatchKey › should return `false` if a does not include b | PORT | B01 | Nested subset mismatch must not match (non-match case) |
| 23 | core/utils › partialMatchKey › should return `true` if array a includes array b | COVERED | B01 | List prefix match [1,2,3] vs [1,2] |
| 24 | core/utils › partialMatchKey › should return `false` if a is shorter and b has a trailing undefined | PORT | B01 | Shorter key vs longer filter does not match |
| 25 | core/utils › partialMatchKey › should return `false` if a is null and b is not | PORT | B01 | Null part vs non-null filter part must not match |
| 26 | core/utils › partialMatchKey › should return `false` if a contains null and b is not | PORT | B01 | Null nested in map vs non-null filter must not match |
| 27 | core/utils › partialMatchKey › should return `false` if b is null and a is not | PORT | B01 | Non-null part vs null filter part must not match |
| 28 | core/utils › partialMatchKey › should return `false` if b contains null and a is not | PORT | B01 | Non-null nested vs null filter value must not match |
| 29 | core/utils › partialMatchKey › should treat undefined object properties as matching missing properties | N/A | - | JS undefined property equals missing property |
| 30 | core/utils › partialMatchKey › should not match an array element against an empty object | PORT | B01 | List part must not match a map part |
| 31 | core/utils › partialMatchKey › should not match an object with numeric keys against an array element | N/A | - | JS object with numeric keys vs array; maps have String keys |
| 32 | core/utils › replaceEqualDeep › should return the previous value when the next value is an equal primitive | N/A | - | Primitives have no identity in Kotlin/Swift |
| 33 | core/utils › replaceEqualDeep › should return the next value when the previous value is a different value | N/A | - | Primitives have no identity |
| 34 | core/utils › replaceEqualDeep › should return the next value when the previous value is a different type | N/A | - | JS dynamic type change |
| 35 | core/utils › replaceEqualDeep › should return the previous value when the next value is an equal array | FEATURE | structural sharing (replaceEqualDeep) | Equal array keeps previous reference; §11 |
| 36 | core/utils › replaceEqualDeep › should return a copy when the previous value is a different array subset | FEATURE | structural sharing (replaceEqualDeep) | Shorter array is a copy; §11 |
| 37 | core/utils › replaceEqualDeep › should return a copy when the previous value is a different array superset | FEATURE | structural sharing (replaceEqualDeep) | Longer array is a copy; §11 |
| 38 | core/utils › replaceEqualDeep › should return the previous value when the next value is an equal empty array | FEATURE | structural sharing (replaceEqualDeep) | Equal empty array keeps previous reference |
| 39 | core/utils › replaceEqualDeep › should return the previous value when the next value is an equal empty object | FEATURE | structural sharing (replaceEqualDeep) | Equal empty object keeps previous reference |
| 40 | core/utils › replaceEqualDeep › should return the previous value when the next value is an equal object | FEATURE | structural sharing (replaceEqualDeep) | Equal object keeps previous reference |
| 41 | core/utils › replaceEqualDeep › should replace different values in objects | FEATURE | structural sharing (replaceEqualDeep) | Changed object values replaced, unchanged ones reused |
| 42 | core/utils › replaceEqualDeep › should replace different values in arrays | FEATURE | structural sharing (replaceEqualDeep) | Changed array items replaced, unchanged ones reused |
| 43 | core/utils › replaceEqualDeep › should replace different values in arrays when the next value is a subset | FEATURE | structural sharing (replaceEqualDeep) | Array subset case reuses unchanged items |
| 44 | core/utils › replaceEqualDeep › should replace different values in arrays when the next value is a superset | FEATURE | structural sharing (replaceEqualDeep) | Array superset case reuses unchanged items |
| 45 | core/utils › replaceEqualDeep › should copy objects which are not arrays or objects | N/A | - | JS Date/Map class instances in sharing |
| 46 | core/utils › replaceEqualDeep › should support equal objects which are not arrays or objects | N/A | - | JS non-plain objects equality |
| 47 | core/utils › replaceEqualDeep › should support non equal objects which are not arrays or objects | N/A | - | JS non-plain objects inequality |
| 48 | core/utils › replaceEqualDeep › should support objects which are not plain arrays | N/A | - | JS non-plain array-likes |
| 49 | core/utils › replaceEqualDeep › should replace all parent objects if some nested value changes | FEATURE | structural sharing (replaceEqualDeep) | Nested change replaces all parent objects, siblings reused |
| 50 | core/utils › replaceEqualDeep › should replace all parent arrays if some nested value changes | FEATURE | structural sharing (replaceEqualDeep) | Nested change replaces all parent arrays |
| 51 | core/utils › replaceEqualDeep › should correctly handle objects with the same number of properties and one property being undefined | N/A | - | JS undefined-valued property counting |
| 52 | core/utils › replaceEqualDeep › should be able to share values that contain undefined | N/A | - | JS undefined values |
| 53 | core/utils › replaceEqualDeep › should return the previous value when both values are an array of undefined | N/A | - | JS array of undefined |
| 54 | core/utils › replaceEqualDeep › should return the previous value when both values are an array that contains undefined | N/A | - | JS array containing undefined |
| 55 | core/utils › replaceEqualDeep › should stop structural sharing once the recursion depth exceeds the limit | N/A | - | JS recursion-depth guard for plain objects |
| 56 | core/utils › matchMutation › should return false if mutationKey options is undefined | PORT | §7 | Mutation without key never matches a key filter (MutationFilters) |
| 57 | core/utils › keepPreviousData › should return the parameter as is | COVERED | B20 | placeholderData function form returns previous data (no keepPreviousData helper) |
| 58 | core/utils › addToArray (append) › should add item to the end of the array | COVERED | B34 | Append item to end of pages |
| 59 | core/utils › addToArray (append) › should not exceed max if provided | COVERED | B36 | maxPages drops oldest when appending |
| 60 | core/utils › addToArray (append) › should not exceed max when items already exceed max | PORT | B36 | Append when pages already exceed max keeps last max |
| 61 | core/utils › addToArray (append) › should add item to the end of the array when max = 0 | DIFFERS | B36 | maxPages=0 means unlimited in TanStack; ours drops every page |
| 62 | core/utils › addToArray (append) › should add item to the end of the array when max is undefined | COVERED | B34 | No max: append keeps all pages |
| 63 | core/utils › addToArray (prepend) › should add an item to the start of the array | COVERED | B34 | Prepend item to start of pages |
| 64 | core/utils › addToArray (prepend) › should respect the max argument | COVERED | B36 | maxPages drops newest when prepending |
| 65 | core/utils › addToArray (prepend) › should not exceed max when items already exceed max | PORT | B36 | Prepend when pages already exceed max keeps first max |
| 66 | core/utils › addToArray (prepend) › should not remove any items if max = 0 | DIFFERS | B36 | maxPages=0 means unlimited in TanStack; ours drops every page |
| 67 | core/utils › addToArray (prepend) › should not remove any items if max is undefined | COVERED | B34 | No max: prepend keeps all pages |
| 68 | core/utils › hashKey › should hash primitives correctly | N/A | - | Hash string equals JSON.stringify; we have no hash strings |
| 69 | core/utils › hashKey › should hash objects with sorted keys consistently | COVERED | B01 | Map key order irrelevant to key equality |
| 70 | core/utils › hashKey › should hash arrays consistently | COVERED | B01 | Map order irrelevant inside key list |
| 71 | core/utils › hashKey › should handle nested objects with sorted keys | PORT | B01 | Nested map key order irrelevant to key equality |
| 72 | core/utils › hashKey › should hash undefined object properties the same as missing properties | N/A | - | JS undefined property same as missing |
| 73 | core/utils › isValidTimeout › should accept valid timeout values | N/A | - | JS setTimeout range check for accepted values |
| 74 | core/utils › isValidTimeout › should reject a negative timeout value | FEATURE | duration validation | Negative staleTime/gcTime/interval rejected as invalid timeout |
| 75 | core/utils › isValidTimeout › should reject NaN | N/A | - | JS NaN number |
| 76 | core/utils › isValidTimeout › should reject Infinity | N/A | - | JS Infinity as setTimeout value; ours Duration.INFINITE handled |
| 77 | core/utils › isValidTimeout › should reject a string timeout value | N/A | - | JS string timeout; typed Duration |
| 78 | core/utils › isValidTimeout › should reject undefined | N/A | - | JS undefined timeout; typed Duration |
| 79 | core/utils › ensureQueryFn › should return a function that resolves to initialPromise when queryFn is missing and initialPromise is provided | FEATURE | initialPromise | queryFn missing: resolves with supplied initialPromise |
| 80 | core/utils › ensureQueryFn › should return a function that rejects when initialPromise rejects | FEATURE | initialPromise | Rejecting initialPromise rejects the fetch |
| 81 | core/utils › ensureQueryFn › should return a function that rejects with missing queryFn error when queryFn is set to skipToken | FEATURE | skipToken | queryFn=skipToken gives Missing queryFn error; D09 covers only absent fn |
| 82 | core/utils › shouldThrowError › should return the result of executing throwOnError if throwOnError parameter is a function | N/A | - | throwOnError rethrow to React error boundary; native errors are state |
| 83 | core/utils › shouldThrowError › should return throwOnError parameter itself if throwOnError is not a function | N/A | - | throwOnError boolean option; React error boundary |
| 84 | core/utils › addConsumeAwareSignal › should allow page parameters to be passed to URLSearchParams | N/A | - | JS URLSearchParams spread of context |
| 85 | core/utils › addConsumeAwareSignal › should expose the signal on the query context while preserving its properties | N/A | - | JS AbortSignal lazy getter on query context |
| 86 | core/utils › addConsumeAwareSignal › should call onCancelled immediately when the signal is already aborted on first access | N/A | - | JS AbortSignal already aborted |
| 87 | core/utils › addConsumeAwareSignal › should flag cancellation when the consumed signal aborts, mirroring streamed/infinite queries | N/A | - | JS AbortSignal consume tracking; cancel is Job/Task |
| 88 | core/utils › addConsumeAwareSignal › should consume the signal only once across repeated accesses | N/A | - | JS AbortSignal consumed once |

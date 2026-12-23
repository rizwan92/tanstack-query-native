# Changelog

Versions follow [Semantic Versioning](https://semver.org). Until 1.0 every release is `0.x` and may change the API.
Kotlin artifacts and the Swift package share one version; each release is a git tag `v<version>`.

## 0.1.0-alpha06

Found while checking Atra's cache journeys on an iPhone.

- **Swift fix:** with an optional page param (a cursor `String?`), `getNextPageParam: { last, _, _, _ in
  last.nextCursor }` returned `.some(nil)` at the end, which counted as a next page. `hasNextPage` stayed true and
  `fetchNextPage` and refetches loaded the first page again. A nil cursor now means no page, as TanStack's `null`
  does; the same for `getPreviousPageParam`. Kotlin's nullable params were already right.

## 0.1.0-alpha05

Found while checking Atra's caching on devices.

- **Swift:** `InfiniteQueryResult` names its main members (`data`, `error`, `status`, `fetchStatus`,
  `dataUpdatedAt`, `isStale`, `isPending`, `isSuccess`, `isError`, `isFetching`, `isLoading`, `isRefetching`).
  They now resolve inside extensions and closures too, where Swift skips dynamic member lookup, so apps no longer
  need `base.data`.

## 0.1.0-alpha04

Found while moving Atra's map discovery onto the library.

- **Swift parity:** `setQueryData` and `setQueriesData` take `updatedAt:` (clock milliseconds), as Kotlin already
  did. A copy restored from disk keeps its own fetch time, so `staleTime` decides whether it refetches.

## 0.1.0-alpha03

First release shipped by the release pipeline.

- **CI:** every push and pull request runs the Kotlin tests (Linux) and the Swift tests (macOS).
- **Releases:** a push to `main` with a new version in `kotlin/gradle.properties` (and its section here) tests,
  publishes `query-core` and `query-compose` to Maven Central, tags `v<version>` for Swift Package Manager and
  creates the GitHub Release.
- **Kotlin coordinates:** `io.github.rizwan92.querynative:query-core` and `:query-compose` (Maven Central, no token).
- **Docs:** install steps in the README; guides in `docs/`.
- Maven POMs carry the name, description, MIT licence, developer and source links; sources and javadoc jars.
- **Swift fix:** a garbage-collection, stale or polling timer that had already woken up kept running after it was
  replaced, so a mutation could be removed as soon as it finished instead of `gcTime` later. Each timer now checks
  that it was not cancelled before it acts.

## 0.1.0-alpha02

Found while moving the first app (Atra) onto the library.

- **Kotlin:** `query-core` and `query-compose` compile to Java 11 bytecode (was 17). Apps that still target
  Java 11 could not inline `getQueryData` / `setQueryData`.
- One version for all Kotlin modules, in `kotlin/gradle.properties`.

## 0.1.0-alpha01

First working version: queries, mutations, infinite and streamed queries, cache API, `useQueries`, persistence,
Compose and SwiftUI adapters, with the TanStack Query test suite ported (see `conformance/`).

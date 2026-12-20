# Changelog

Versions follow [Semantic Versioning](https://semver.org). Until 1.0 every release is `0.x` and may change the API.
Kotlin artifacts and the Swift package share one version; each release is a git tag `v<version>`.

## 0.1.0-alpha02

Found while moving the first app (Atra) onto the library.

- **Kotlin:** `query-core` and `query-compose` compile to Java 11 bytecode (was 17). Apps that still target
  Java 11 could not inline `getQueryData` / `setQueryData`.
- One version for all Kotlin modules, in `kotlin/gradle.properties`.

## 0.1.0-alpha01

First working version: queries, mutations, infinite and streamed queries, cache API, `useQueries`, persistence,
Compose and SwiftUI adapters, with the TanStack Query test suite ported (see `conformance/`).

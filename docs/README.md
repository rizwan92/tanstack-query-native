# Documentation

Guides for using tanstack-query-native in an app. Install steps are in the
[main README](../README.md#install). The full behaviour list is in [SPEC.md](../SPEC.md).

- [concepts.md](concepts.md): the mental model. Query keys, stale and fresh data, `gcTime`, `status` and `fetchStatus`, refetch triggers, retries, cancellation, invalidation, optimistic updates. Read this first.
- [android.md](android.md): Kotlin and Jetpack Compose. Setup, queries, mutations, infinite lists, dependent queries, invalidation, prefetch, ViewModels, errors.
- [ios.md](ios.md): Swift and SwiftUI. Setup, `@Query`, `@Mutation`, `@InfiniteQuery`, observers in an `@Observable` model, errors.
- [cache-api.md](cache-api.md): every `QueryClient` method on Kotlin and Swift side by side, with filters.
- [persistence.md](persistence.md): `dehydrate`, `hydrate`, persisters that save the cache to disk, and streamed queries.
- [testing.md](testing.md): testing code that uses the library with a test clock and retries off.
- [differences.md](differences.md): what differs from TanStack Query, what is out of scope, and what is not built yet.
- [releasing.md](releasing.md): how a version is published, and the one-time Maven Central setup (maintainers).

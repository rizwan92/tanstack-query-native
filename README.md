# tanstack-query-native

The [TanStack Query](https://tanstack.com/query) mental model for native apps: one server-state cache
with queries, mutations, infinite lists, invalidation, retries, cancellation and background refetch.
Two native libraries with the same API and the same tested behaviour:

| Platform | Core | UI adapter | Install |
|---|---|---|---|
| Android / JVM (Kotlin) | `query-core` | `query-compose` | Gradle (local for now) |
| iOS / macOS (Swift) | `QueryNative` | `QueryNativeSwiftUI` | Swift Package Manager (local for now) |

Works with any architecture (MVVM, MVI, TCA, Clean, none): the core has no UI code, and you bring
your own fetch function (Retrofit, Ktor, URLSession, Alamofire, GraphQL…).

**Status:** pre-release, not published. Behaviour is defined in [SPEC.md](SPEC.md); each numbered
behaviour (B01…) has a test with that id on both platforms.

## Layout

```
SPEC.md            the behaviour both libraries follow
kotlin/            Gradle build: query-core (JVM), query-compose (Android)
Package.swift      Swift package (must stay at the repo root for SwiftPM)
swift/Sources/     QueryNative, QueryNativeSwiftUI
swift/Tests/       QueryNativeTests
```

## Develop

```bash
cd kotlin && ./gradlew check
swift test
```

## Credits

Inspired by TanStack Query (MIT). This is an independent re-implementation, not affiliated with TanStack.

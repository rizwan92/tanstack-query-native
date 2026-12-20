# tanstack-query-native

The [TanStack Query](https://tanstack.com/query) mental model for native apps: one server-state cache
with queries, mutations, infinite lists, invalidation, retries, cancellation and background refetch.
Two native libraries with the same API and the same tested behaviour:

| Platform | Core | UI adapter | Install |
|---|---|---|---|
| Android / JVM (Kotlin) | `query-core` | `query-compose` | Gradle, from Maven Central |
| iOS / macOS / tvOS / watchOS / visionOS (Swift) | `QueryNative` | `QueryNativeSwiftUI` | Swift Package Manager |

Works with any architecture (MVVM, MVI, TCA, Clean, none): the core has no UI code, and you bring
your own fetch function (Retrofit, Ktor, URLSession, Alamofire, GraphQL…).

**Status:** pre-release (`0.x`); the API may still change. Behaviour is defined in [SPEC.md](SPEC.md); each
numbered behaviour (B01…) has a test with that id on both platforms. Changes per version: [CHANGELOG.md](CHANGELOG.md).

[![CI](https://github.com/rizwan92/tanstack-query-native/actions/workflows/ci.yml/badge.svg)](https://github.com/rizwan92/tanstack-query-native/actions/workflows/ci.yml)
[Latest release](https://github.com/rizwan92/tanstack-query-native/releases)

## Install

Replace `0.1.0-alpha03` below with the [latest release](https://github.com/rizwan92/tanstack-query-native/releases).

### Android / JVM (Gradle)

Releases are on Maven Central: no token and no extra repository. With `mavenCentral()` in your repositories
(new Android projects have it), add to your module's `build.gradle.kts`:

```kotlin
dependencies {
    implementation("io.github.rizwan92.querynative:query-compose:0.1.0-alpha03") // Compose apps (includes query-core)
    // or, without Compose (plain Kotlin/JVM, Views, a ViewModel only):
    // implementation("io.github.rizwan92.querynative:query-core:0.1.0-alpha03")
}
```

Needs: Android minSdk 24, Java 11 bytecode or newer, Kotlin 2.2+, kotlinx-coroutines 1.10+.

### iOS / macOS (Swift Package Manager)

In Xcode: **File → Add Package Dependencies…**, enter `https://github.com/rizwan92/tanstack-query-native`,
choose **Exact Version** `0.1.0-alpha03`, and add `QueryNative` (and `QueryNativeSwiftUI` for SwiftUI) to your target.

In `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/rizwan92/tanstack-query-native", exact: "0.1.0-alpha03"),
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "QueryNative", package: "tanstack-query-native"),
        .product(name: "QueryNativeSwiftUI", package: "tanstack-query-native"),
    ]),
]
```

Needs: Swift 6.2 (Xcode 26), iOS 17 / macOS 14 / tvOS 17 / watchOS 10 / visionOS 1. Pre-release versions must
be picked with **Exact Version**; SwiftPM skips them in "Up to Next Major".

## Quick start

One client for the app, then read with a query and write with a mutation. Same names on both platforms.

**Kotlin (Jetpack Compose)**

```kotlin
// Once, e.g. in Application.onCreate (main thread):
val queryClient = QueryClient(
    focusManager = AndroidFocusManager(),           // refetch stale data when the app comes back
    onlineManager = AndroidOnlineManager(context),  // pause while offline, refetch on reconnect
)

// In your Activity:
setContent { QueryClientProvider(queryClient) { TodosScreen(api) } }

val todosKey = queryKeyOf("todos")

@Composable
fun TodosScreen(api: TodoApi) {
    val todos by rememberQuery(QueryOptions(todosKey, staleTime = StaleTime(1.minutes)) { api.todos() })
    val add = rememberMutation(
        MutationOptions<Todo, String, Unit>(
            mutationFn = { title -> api.addTodo(title) },
            onSuccess = { _, _, _ -> client.invalidateQueries(todosKey) }, // every screen showing todos refetches
        ),
    )
    when {
        todos.isPending -> Text("Loading…")
        todos.isError -> Text("Failed: ${todos.error?.message}")
        else -> Column {
            todos.data.orEmpty().forEach { Text(it.title) }
            Button(onClick = { add.mutate("Buy milk") }, enabled = !add.state.isPending) { Text("Add") }
        }
    }
}
```

**Swift (SwiftUI)**

```swift
import QueryNative
import QueryNativeSwiftUI
import SwiftUI

enum Todos {
    static let key = QueryKey("todos")
    static func list(_ api: TodoAPI) -> QueryOptions<[Todo]> {
        QueryOptions(queryKey: key, queryFn: { _ in try await api.todos() }, staleTime: .minutes(1))
    }
    static func add(_ api: TodoAPI) -> MutationOptions<Todo, String, Void> {
        MutationOptions(
            mutationFn: { title, _ in try await api.addTodo(title) },
            onSuccess: { _, _, _, context in await context.client.invalidateQueries(key) }
        )
    }
}

@main
struct TodoApp: App {
    private let queryClient = QueryClient()
    var body: some Scene {
        // .queryClient also refetches on return to the app and pauses while offline.
        WindowGroup { TodosView().queryClient(queryClient) }
    }
}

struct TodosView: View {
    @Query(Todos.list(.live)) private var todos
    @Mutation(Todos.add(.live)) private var add
    // Options built in init (an injected api) need the full wrapper type:
    // @Query<[Todo], [Todo]> private var todos: QueryResult<[Todo]>, then _todos = Query(Todos.list(api)).

    var body: some View {
        if let list = todos.data {
            List(list) { Text($0.title) }
            Button("Add") { add.mutate("Buy milk") }.disabled(add.isPending)
        } else if todos.isError {
            Text("Failed: \(todos.error?.localizedDescription ?? "")")
        } else {
            ProgressView()
        }
    }
}
```

More: [docs/](docs/README.md) (concepts, Android, iOS, cache API, persistence, testing, differences from TanStack).

## Releases

Maintainers: bump `version` in `kotlin/gradle.properties` and add a `## <version>` section to `CHANGELOG.md` in the
same push to `main`. The [release workflow](.github/workflows/release.yml) then runs every test, publishes the
Kotlin artifacts to Maven Central, tags `v<version>` (what Swift Package Manager installs) and creates the
GitHub Release with the changelog section. Pushes without a version change only run [CI](.github/workflows/ci.yml).
One-time setup and details: [docs/releasing.md](docs/releasing.md).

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

# Testing

Tests should not wait in real time and should not hit the network. The library takes time, focus and
network as inputs, so a test can control all three.

Rules for every test:

1. Make a new `QueryClient` for each test. Do not share the app's client.
2. Turn retries off. Otherwise a failing function retries 3 times with 1 s, 2 s and 4 s delays.
3. Use a clock you control. Never `sleep` in a test.
4. Pass a fake API to the query options. Options are plain values, so this is easy.

## Android

`QueryClock` is an interface with `now()` and `sleep(millis)`. The library's own tests use a clock tied to
the `kotlinx-coroutines-test` scheduler. The class is in the test sources and is not published, so copy it:

```kotlin
@OptIn(ExperimentalCoroutinesApi::class)
class TestClock(private val scheduler: TestCoroutineScheduler) : QueryClock {
    override fun now(): Long = 1_000_000L + scheduler.currentTime   // never 0
    override suspend fun sleep(millis: Long) = delay(millis)
}

@OptIn(ExperimentalCoroutinesApi::class)
fun TestScope.testClient(
    focus: FocusManager = FocusManager(),
    online: OnlineManager = OnlineManager(),
): QueryClient = QueryClient(
    defaultOptions = DefaultOptions(queries = QueryDefaults(retry = RetryPolicy.Never)),
    clock = TestClock(testScheduler),
    focusManager = focus,
    onlineManager = online,
    scope = CoroutineScope(backgroundScope.coroutineContext + SupervisorJob(backgroundScope.coroutineContext.job)),
    notifyManager = NotifyManager(),   // do not share the global notify manager between tests
)
```

Add `testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test")` to your build.
The client runs its fetches and timers in `backgroundScope`, so they use virtual time.

```kotlin
@Test
fun refetchesAfterStaleTime() = runTest {
    val client = testClient()
    var calls = 0
    val options = QueryOptions(queryKeyOf("todos"), staleTime = StaleTime(10.seconds)) { calls++; listOf(Todo(1, "a")) }

    val observer = QueryObserver(client, options)
    observer.subscribe()
    runCurrent()                                         // run the fetch
    assertEquals(listOf(Todo(1, "a")), observer.result.value.data)
    assertEquals(1, calls)

    advanceTimeBy(11_000); runCurrent()                  // the data is stale now; a trigger refetches it
    client.focusManager.setFocused(false); client.focusManager.setFocused(true); runCurrent()
    assertEquals(2, calls)
    observer.unsubscribe()
}
```

Seed the cache instead of calling an API: `client.setQueryData<List<Todo>>(queryKeyOf("todos")) { listOf(Todo(1, "a")) }`,
and use a long `staleTime` so the screen does not refetch.

Test the network: pass `OnlineManager(initiallyOnline = false)`. A fetch pauses (`fetchStatus == FetchStatus.Paused`).
Call `online.setOnline(true)` and it runs. For focus, use `FocusManager` and `setFocused`.

Test a Compose screen with `createComposeRule()` and wrap it:

```kotlin
composeRule.setContent { QueryClientProvider(client) { TodoList(fakeApi) } }
```

## iOS

`ManualQueryClock` is public in `QueryNative`. Time only moves when you call `advance(by:)`.

```swift
@MainActor
final class TodoTests: XCTestCase {
    func testRefetchesAfterStaleTime() async {
        let clock = ManualQueryClock()
        let focus = FocusManager()
        let client = QueryClient(
            defaultOptions: DefaultOptions(queries: QueryDefaults(retry: 0)),
            clock: clock, focusManager: focus
        )
        let calls = CallCounter()
        let options = QueryOptions<[Todo]>(
            queryKey: ["todos"],
            queryFn: { _ in calls.increment(); return [Todo(id: 1, title: "a", done: false)] },
            staleTime: .seconds(10)
        )

        let observer = QueryObserver(client: client, options: options)
        let subscription = observer.subscribe()
        await waitUntil { observer.result.isSuccess }
        XCTAssertEqual(calls.value, 1)

        await clock.advance(by: 11_000)       // now stale
        focus.setFocused(false); focus.setFocused(true)   // a trigger refetches stale data
        await waitUntil { calls.value == 2 }
        subscription.cancel()
    }
}

/// Query functions run off the main actor, so the counter must be thread-safe.
final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}

/// Query functions run off the main actor, so results arrive a little later. Yield until the condition holds.
@MainActor
func waitUntil(_ condition: () -> Bool) async {
    for _ in 0..<200_000 {
        if condition() { return }
        await Task.yield()
    }
    XCTFail("Timed out")
}
```

Helpers on the clock: `ManualQueryClock.settle()` lets queued main-actor work run. `clock.workSleeperCount` counts tasks
asleep for real work (your function's own sleep, retry delays, intervals), not the library's gc timers.
Seed data with `client.setQueryData(["todos"], [Todo(...)])`.

Test the network with `OnlineManager(isOnline: false)` passed as `onlineManager:`. Then call `setOnline(true)`.

Test a SwiftUI view by giving it a test client. Pass `wirePlatform: false` so the real `scenePhase` and
`NWPathMonitor` do not change your managers:

```swift
TodoList().queryClient(client, wirePlatform: false)
```

## What to test

- Your query functions: given a fake API, do they return the right data and throw the right errors?
- Your mutation hooks: does the optimistic update write the cache, and does the rollback restore it? Call
  `mutateAsync` (Kotlin: on the `MutationObserver`) and read `getQueryData` after a failure.
- Keys: invalidating `["todos"]` must refetch every todo list. A wrong key is a silent bug.
- Screens: loading, error and data states, with a seeded or fake-backed client.

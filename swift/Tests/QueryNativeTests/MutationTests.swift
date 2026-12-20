import XCTest
@testable import QueryNative

/// B38–B46: mutations.
@MainActor
final class MutationTests: XCTestCase {
    func test_B38_hookOrderAndContext() async {
        let env = TestEnv()
        let log = Recorder<String>()
        let fnLog = Box<[String]>([])
        let shouldFail = Box(false)
        let options = MutationOptions<String, Int, String>(
            mutationFn: { value, _ in
                fnLog.update { $0.append("fn \(value)") }
                if shouldFail.value { throw TestError() }
                return "saved \(value)"
            },
            onMutate: { value, _ in
                log.append("onMutate \(value)")
                return "ctx \(value)"
            },
            onSuccess: { data, _, context, _ in log.append("onSuccess \(data) \(context ?? "-")") },
            onError: { _, _, context, _ in log.append("onError \(context ?? "-")") },
            onSettled: { data, error, _, context, _ in
                log.append("onSettled \(data ?? "nil") \(error == nil ? "ok" : "err") \(context ?? "-")")
            }
        )
        let observer = MutationObserver(client: env.client, options: options)
        observer.mutate(
            1,
            onSuccess: { data, _, context in log.append("call.onSuccess \(data) \(context ?? "-")") },
            onSettled: { _, _, _, context in log.append("call.onSettled \(context ?? "-")") }
        )
        await waitUntil { log.count == 5 }
        XCTAssertEqual(fnLog.value, ["fn 1"])
        XCTAssertEqual(log.values, [
            "onMutate 1",
            "onSuccess saved 1 ctx 1",
            "onSettled saved 1 ok ctx 1",
            "call.onSuccess saved 1 ctx 1",
            "call.onSettled ctx 1",
        ])
        XCTAssertEqual(observer.state.context, "ctx 1")

        log.values = []
        shouldFail.value = true
        observer.mutate(2, onError: { _, _, context in log.append("call.onError \(context ?? "-")") })
        await waitUntil { log.count == 4 }
        XCTAssertEqual(log.values, ["onMutate 2", "onError ctx 2", "onSettled nil err ctx 2", "call.onError ctx 2"])
        XCTAssertTrue(observer.isError)
    }

    func test_B39_optimisticUpdateAndRollback() async {
        let env = TestEnv()
        let client = env.client
        let todos = QueryObserver(
            client: client, options: QueryOptions<[String]>(queryKey: ["todos"], queryFn: { _ in ["a"] }, staleTime: .infinite)
        )
        let seen = Recorder<[String]>()
        todos.subscribe { if let data = $0.data { seen.append(data) } }
        await waitUntil { todos.result.data == ["a"] }

        let observer = MutationObserver(client: client, options: MutationOptions<String, String, [String]>(
            mutationFn: { _, _ in throw TestError("offline") },
            onMutate: { title, _ in
                let previous = client.getQueryData(["todos"], as: [String].self) ?? []
                client.setQueryData(["todos"], previous + [title])
                return previous
            },
            onError: { _, _, previous, _ in
                if let previous { client.setQueryData(["todos"], previous) }
            }
        ))
        do {
            try await observer.mutateAsync("b")
            XCTFail("must throw")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("offline"))
        }
        XCTAssertEqual(seen.values, [["a"], ["a", "b"], ["a"]], "observers see the optimistic write and the rollback")
        XCTAssertEqual(client.getQueryData(["todos"], as: [String].self), ["a"])
    }

    func test_B40_awaitedInvalidationDelaysSuccess() async {
        let env = TestEnv()
        let client = env.client
        let latch = Box<Latch?>(nil)
        let version = Box(1)
        let todos = QueryObserver(client: client, options: QueryOptions<Int>(queryKey: ["todos"], queryFn: { _ in
            if let gate = latch.value { try await gate.wait() }
            return version.value
        }))
        todos.subscribe()
        await waitUntil { todos.result.data == 1 }

        let gate = Latch()
        latch.value = gate
        version.value = 2
        let observer = MutationObserver(client: client, options: MutationOptions<Int, Int, Void>(
            mutationFn: { value, _ in value },
            onSuccess: { _, _, _, _ in await client.invalidateQueries(["todos"]) }
        ))
        observer.mutate(5)
        await waitUntil { gate.waiterCount == 1 }
        await settle()
        XCTAssertTrue(observer.isPending, "success waits for the awaited refetch")
        gate.open()
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(todos.result.data, 2)
        XCTAssertEqual(observer.data, 5)
    }

    func test_B41_mutationsAreNotDeduplicated() async {
        let env = TestEnv()
        let counter = Counter()
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(mutationFn: { _, _ in
            counter.increment()
        }))
        observer.mutate(1)
        observer.mutate(1)
        await waitUntil { counter.value == 2 }
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(env.client.mutationCache.mutations.count, 2)
    }

    func test_B42_sameScopeRunsOneAtATime() async {
        let env = TestEnv()
        let started = Box<[Int]>([])
        let latches = [1: Latch(), 2: Latch()]
        let scoped = MutationOptions<Int, Int, Void>(mutationFn: { value, _ in
            started.update { $0.append(value) }
            try await latches[value]!.wait()
            return value
        }, scope: "profile")
        let first = MutationObserver(client: env.client, options: scoped)
        let second = MutationObserver(client: env.client, options: scoped)
        first.mutate(1)
        second.mutate(2)
        await waitUntil { latches[1]!.waiterCount == 1 }
        await settle()
        XCTAssertEqual(started.value, [1])
        XCTAssertTrue(second.isPaused)
        XCTAssertTrue(second.isPending)
        latches[1]!.open()
        await waitUntil { latches[2]!.waiterCount == 1 }
        XCTAssertEqual(started.value, [1, 2])
        XCTAssertFalse(second.isPaused)
        latches[2]!.open()
        await waitUntil { second.isSuccess }

        let parallelStarted = Box<[Int]>([])
        let gate = Latch()
        let unscoped = MutationOptions<Int, Int, Void>(mutationFn: { value, _ in
            parallelStarted.update { $0.append(value) }
            try await gate.wait()
            return value
        })
        let a = MutationObserver(client: env.client, options: unscoped)
        let b = MutationObserver(client: env.client, options: unscoped)
        a.mutate(1)
        b.mutate(2)
        await waitUntil { gate.waiterCount == 2 }
        XCTAssertFalse(b.isPaused)
        gate.open()
    }

    func test_B43_offlineMutationWaitsPaused() async {
        let env = TestEnv()
        let counter = Counter()
        let options = MutationOptions<Int, Int, Void>(mutationFn: { value, _ in
            counter.increment()
            return value
        })
        env.online.setOnline(false)
        let observer = MutationObserver(client: env.client, options: options)
        observer.mutate(1)
        await settle()
        XCTAssertEqual(observer.status, .pending)
        XCTAssertTrue(observer.isPaused)
        XCTAssertEqual(counter.value, 0)
        env.online.setOnline(true)
        await waitUntil { observer.isSuccess }
        XCTAssertEqual(counter.value, 1)

        env.online.setOnline(false)
        let second = MutationObserver(client: env.client, options: options)
        second.mutate(2)
        await settle()
        XCTAssertTrue(second.isPaused)
        await env.client.resumePausedMutations()
        XCTAssertTrue(second.isPaused, "offline, resumePausedMutations leaves them paused (D33)")
        XCTAssertEqual(counter.value, 1)
        env.online.setOnline(true)
        await waitUntil { second.isSuccess }
        XCTAssertEqual(counter.value, 2)

        var always = options
        always.networkMode = .always
        let third = MutationObserver(client: env.client, options: always)
        let value = try? await third.mutateAsync(3)
        XCTAssertEqual(value, 3)
    }

    func test_B44_perCallCallbacksOnlyForLatestCall() async {
        let env = TestEnv()
        let latches = [1: Latch(), 2: Latch()]
        let optionHook = Recorder<Int>()
        let perCall = Recorder<Int>()
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(
            mutationFn: { value, _ in
                try await latches[value]!.wait()
                return value
            },
            onSuccess: { data, _, _, _ in optionHook.append(data) }
        ))
        observer.mutate(1, onSuccess: { data, _, _ in perCall.append(data) })
        observer.mutate(2, onSuccess: { data, _, _ in perCall.append(data) })
        await waitUntil { latches[1]!.waiterCount == 1 && latches[2]!.waiterCount == 1 }
        latches[1]!.open()
        await waitUntil { optionHook.count == 1 }
        latches[2]!.open()
        await waitUntil { observer.isSuccess }
        await settle()
        XCTAssertEqual(optionHook.values, [1, 2], "option hooks run for every call")
        XCTAssertEqual(perCall.values, [2], "per-call callbacks only for the latest call")
        XCTAssertEqual(observer.data, 2)
    }

    func test_B45_mutationDefaultsByKeyPrefix() async throws {
        let env = TestEnv()
        let attempts = Counter()
        env.client.setMutationDefaults(["todos"], MutationDefaults(
            mutationFn: { variables, _ in
                if attempts.increment() == 1 { throw TestError() }
                return "saved \(variables)"
            },
            retry: 1,
            retryDelay: 0
        ))
        let observer = MutationObserver(
            client: env.client, options: MutationOptions<String, Int, Void>(mutationKey: ["todos", "add"])
        )
        let data = try await observer.mutateAsync(7)
        XCTAssertEqual(data, "saved 7")
        XCTAssertEqual(attempts.value, 2, "retry came from the defaults")

        let other = MutationObserver(client: env.client, options: MutationOptions<String, Int, Void>(mutationKey: ["users"]))
        do {
            try await other.mutateAsync(1)
            XCTFail("no mutationFn outside the prefix")
        } catch {
            XCTAssertTrue(error is QueryError)
        }
    }

    func test_B46_resetReturnsToIdle() async {
        let env = TestEnv()
        let shouldFail = Box(false)
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(mutationFn: { value, _ in
            if shouldFail.value { throw TestError() }
            return value
        }))
        _ = try? await observer.mutateAsync(1)
        XCTAssertEqual(observer.data, 1)
        observer.reset()
        XCTAssertTrue(observer.isIdle)
        XCTAssertNil(observer.data)
        XCTAssertNil(observer.error)
        XCTAssertNil(observer.variables)

        shouldFail.value = true
        _ = try? await observer.mutateAsync(2)
        XCTAssertNotNil(observer.error)
        observer.reset()
        XCTAssertTrue(observer.isIdle)
        XCTAssertNil(observer.error)
    }

    func test_B38_stateFlipsBetweenOptionAndPerCallHooks() async {
        let env = TestEnv()
        let statuses = Recorder<String>()
        let holder = Box<MutationObserver<Int, Int, Void>?>(nil)
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(
            mutationFn: { value, _ in value },
            onSuccess: { _, _, _, _ in statuses.append("option.onSuccess \(holder.value!.status)") },
            onSettled: { _, _, _, _, _ in statuses.append("option.onSettled \(holder.value!.status)") }
        ))
        holder.value = observer
        observer.mutate(
            1,
            onSuccess: { _, _, _ in statuses.append("call.onSuccess \(observer.status)") },
            onSettled: { _, _, _, _ in statuses.append("call.onSettled \(observer.status)") }
        )
        await waitUntil { statuses.count == 4 }
        XCTAssertEqual(statuses.values, [
            "option.onSuccess pending", "option.onSettled pending", "call.onSuccess success", "call.onSettled success",
        ], "D05: option hooks finish before the state flips; per-call hooks run after")
    }

    func test_B38_throwingOptionHookTakesErrorPath() async {
        let env = TestEnv()
        let log = Recorder<String>()
        let observer = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(
            mutationFn: { value, _ in value },
            onSuccess: { _, _, _, _ in throw TestError("hook") },
            onError: { error, _, _, _ in log.append("onError \((error as? TestError)?.message ?? "?")") },
            onSettled: { data, _, _, _, _ in log.append("onSettled \(data.map(String.init) ?? "nil")") }
        ))
        do {
            try await observer.mutateAsync(1)
            XCTFail("must throw")
        } catch {
            XCTAssertEqual(error as? TestError, TestError("hook"))
        }
        XCTAssertEqual(log.values, ["onError hook", "onSettled nil"])
        XCTAssertTrue(observer.isError)

        let plain = MutationObserver(client: env.client, options: MutationOptions<Int, Int, Void>(mutationFn: { value, _ in value }))
        let after = Recorder<Int>()
        plain.mutate(2, onSuccess: { _, _, _ in throw TestError("ignored") }, onSettled: { data, _, _, _ in after.append(data ?? 0) })
        await waitUntil { after.count == 1 }
        XCTAssertTrue(plain.isSuccess, "a throwing per-call hook is ignored")
    }
}

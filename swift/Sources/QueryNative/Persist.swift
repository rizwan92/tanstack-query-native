import Foundation

// W5-04: the `persister` query option. W5-06: persisting a whole client (`persistQueryClient`), the `Persister`
// interface, the built-in in-memory and file persisters, and the `DehydratedStateCodec` that turns a
// `DehydratedState` into text.

/// Wraps a query function (W5-04), e.g. to answer from storage first or to store each result. Call `queryFn`
/// to run the real fetch. For an infinite query it wraps the whole fetch (every page of a refetch).
public typealias QueryPersister<T> = @Sendable (
    _ queryFn: @escaping @Sendable (QueryFunctionContext) async throws -> T,
    _ context: QueryFunctionContext
) async throws -> T

/// A type-erased persister (from `QueryDefaults`) used for data type `T`.
func typedPersister<T: Sendable>(_ persister: @escaping QueryPersister<any Sendable>) -> QueryPersister<T> {
    { queryFn, context in
        let value = try await persister({ try await queryFn($0) }, context)
        guard let typed = value as? T else {
            throw QueryError.typeMismatch(expected: "\(T.self)", actual: "\(type(of: value))")
        }
        return typed
    }
}

// MARK: Persisted client

/// What a `Persister` stores (TanStack `PersistedClient`).
public struct PersistedClient: Sendable {
    /// Clock time (ms) of the save.
    public var timestamp: Int64
    /// The app's cache version; a snapshot with another buster is discarded on restore.
    public var buster: String
    /// The dehydrated cache.
    public var clientState: DehydratedState

    /// Creates a snapshot.
    public init(timestamp: Int64, buster: String, clientState: DehydratedState) {
        self.timestamp = timestamp
        self.buster = buster
        self.clientState = clientState
    }
}

/// Stores one `PersistedClient` (W5-06): a file, the keychain, a database, memory, …
public protocol Persister: Sendable {
    /// Saves `snapshot`, replacing the previous one.
    func persist(_ snapshot: PersistedClient) async throws
    /// The saved snapshot, or nil.
    func restore() async throws -> PersistedClient?
    /// Deletes the saved snapshot.
    func remove() async throws
}

/// Turns a `DehydratedState` into text and back (W5-06). The library does not know the app's data types, so
/// the app gives the codec; `JSONDehydratedStateCodec` covers `Codable` data.
public protocol DehydratedStateCodec: Sendable {
    /// The state as text.
    func encode(_ state: DehydratedState) throws -> String
    /// The state from `encode`'s text.
    func decode(_ text: String) throws -> DehydratedState
}

/// An error restored from storage: only its description survives encoding.
public struct PersistedError: Error, Sendable, Equatable, CustomStringConvertible {
    /// `String(describing:)` of the original error.
    public let message: String
    /// Creates a restored error.
    public init(message: String) { self.message = message }
    /// The message.
    public var description: String { message }
}

// MARK: JSON codec

/// A JSON `DehydratedStateCodec` for `Codable` data. Register the data type of each key prefix (and the
/// variables / data / context types of each mutation key prefix); queries and mutations with no registered type
/// are left out of the text. The latest matching registration wins. Errors are stored as their description
/// (`PersistedError`); `meta` keeps JSON-like values (strings, numbers, booleans, arrays, maps).
///
/// ```swift
/// var codec = JSONDehydratedStateCodec()
/// codec.register(["todos"], as: [Todo].self)
/// codec.register(["feed"], as: InfiniteData<FeedPage, Int>.self)
/// codec.registerMutation(["addTodo"], variables: NewTodo.self, data: Todo.self)
/// ```
public struct JSONDehydratedStateCodec: DehydratedStateCodec {
    private var queryTypes: [(prefix: QueryKey, type: JSONTypeEntry)] = []
    private var mutationTypes: [(prefix: QueryKey, variables: JSONTypeEntry?, data: JSONTypeEntry?, context: JSONTypeEntry?)] = []

    /// Creates a codec with no registered types.
    public init() {}

    /// Queries whose key starts with `prefix` hold `T`.
    public mutating func register<T: Codable & Sendable>(_ prefix: QueryKey, as type: T.Type) {
        queryTypes.append((prefix, JSONTypeEntry(T.self)))
    }

    /// Mutations whose key starts with `prefix` (`[]` = every mutation, also those without a key) have these
    /// variables.
    public mutating func registerMutation<V: Codable & Sendable>(_ prefix: QueryKey, variables: V.Type) {
        mutationTypes.append((prefix, JSONTypeEntry(V.self), nil, nil))
    }

    /// Mutations whose key starts with `prefix` have these variables and data.
    public mutating func registerMutation<V: Codable & Sendable, D: Codable & Sendable>(
        _ prefix: QueryKey, variables: V.Type, data: D.Type
    ) {
        mutationTypes.append((prefix, JSONTypeEntry(V.self), JSONTypeEntry(D.self), nil))
    }

    /// Mutations whose key starts with `prefix` have these variables, data and `onMutate` context.
    public mutating func registerMutation<V: Codable & Sendable, D: Codable & Sendable, C: Codable & Sendable>(
        _ prefix: QueryKey, variables: V.Type, data: D.Type, context: C.Type
    ) {
        mutationTypes.append((prefix, JSONTypeEntry(V.self), JSONTypeEntry(D.self), JSONTypeEntry(C.self)))
    }

    private func queryType(_ key: QueryKey) -> JSONTypeEntry? {
        queryTypes.last { key.starts(with: $0.prefix) }?.type
    }

    private func mutationType(_ key: QueryKey?) -> (variables: JSONTypeEntry?, data: JSONTypeEntry?, context: JSONTypeEntry?)? {
        guard let entry = mutationTypes.last(where: { key?.starts(with: $0.prefix) ?? $0.prefix.parts.isEmpty }) else {
            return nil
        }
        return (entry.variables, entry.data, entry.context)
    }

    /// The state as JSON. Queries and mutations without a registered type are skipped.
    public func encode(_ state: DehydratedState) throws -> String {
        var encoded = EncodedState(queries: [], mutations: [])
        for query in state.queries {
            guard let type = queryType(query.queryKey) else { continue }
            var data: QueryKeyPart?
            if let value = query.state.data {
                guard let json = try type.encode(value) else { continue }
                data = json
            }
            encoded.queries.append(EncodedQuery(
                queryKey: query.queryKey, queryHash: query.queryHash, queryType: query.queryType,
                dehydratedAt: query.dehydratedAt, meta: query.meta.map(jsonMeta), state: EncodedQueryState(query.state, data: data)
            ))
        }
        for mutation in state.mutations {
            guard let types = mutationType(mutation.mutationKey) else { continue }
            let s = mutation.state
            encoded.mutations.append(EncodedMutation(
                mutationKey: mutation.mutationKey, scope: mutation.scope, meta: mutation.meta.map(jsonMeta),
                state: EncodedMutationState(
                    status: s.status.name, data: try s.data.flatMap { try types.data?.encode($0) },
                    error: s.error.map { String(describing: $0) },
                    variables: try s.variables.flatMap { try types.variables?.encode($0) },
                    context: try s.context.flatMap { try types.context?.encode($0) },
                    failureCount: s.failureCount, failureReason: s.failureReason.map { String(describing: $0) },
                    isPaused: s.isPaused, submittedAt: s.submittedAt
                )
            ))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(encoded), as: UTF8.self)
    }

    /// The state from JSON made by `encode`. Entries whose type is no longer registered are skipped.
    public func decode(_ text: String) throws -> DehydratedState {
        let encoded = try JSONDecoder().decode(EncodedState.self, from: Data(text.utf8))
        var state = DehydratedState()
        for query in encoded.queries {
            guard let type = queryType(query.queryKey) else { continue }
            var queryState = query.state.anyState
            if let data = query.state.data { queryState.data = try type.decode(data) }
            state.queries.append(DehydratedQuery(
                queryKey: query.queryKey, queryHash: query.queryHash, state: queryState,
                meta: query.meta.map(nativeMeta), queryType: query.queryType, dehydratedAt: query.dehydratedAt
            ))
        }
        for mutation in encoded.mutations {
            guard let types = mutationType(mutation.mutationKey) else { continue }
            let e = mutation.state
            var s = AnyMutationState()
            s.status = MutationStatus(name: e.status)
            s.data = try e.data.flatMap { json in try types.data.map { try $0.decode(json) } }
            s.error = e.error.map { PersistedError(message: $0) }
            s.variables = try e.variables.flatMap { json in try types.variables.map { try $0.decode(json) } }
            s.context = try e.context.flatMap { json in try types.context.map { try $0.decode(json) } }
            s.failureCount = e.failureCount
            s.failureReason = e.failureReason.map { PersistedError(message: $0) }
            s.isPaused = e.isPaused
            s.submittedAt = e.submittedAt
            state.mutations.append(DehydratedMutation(
                mutationKey: mutation.mutationKey, state: s, meta: mutation.meta.map(nativeMeta), scope: mutation.scope
            ))
        }
        return state
    }
}

/// Encodes and decodes one registered `Codable` type through a JSON value.
struct JSONTypeEntry: Sendable {
    let encode: @Sendable (any Sendable) throws -> QueryKeyPart?
    let decode: @Sendable (QueryKeyPart) throws -> any Sendable

    init<T: Codable & Sendable>(_ type: T.Type) {
        encode = { value in
            guard let typed = value as? T else { return nil }
            return try JSONDecoder().decode(QueryKeyPart.self, from: JSONEncoder().encode(typed))
        }
        decode = { json in
            try JSONDecoder().decode(T.self, from: JSONEncoder().encode(json))
        }
    }
}

private func jsonMeta(_ meta: QueryMeta) -> [String: QueryKeyPart] {
    meta.compactMapValues(jsonValue)
}

private func jsonValue(_ value: any Sendable) -> QueryKeyPart? {
    switch value {
    case let part as QueryKeyPart: part
    case let string as String: .string(string)
    case let bool as Bool: .bool(bool)
    case let int as Int: .int(int)
    case let double as Double: .double(double)
    case let list as [any Sendable]: .list(list.compactMap(jsonValue))
    case let map as [String: any Sendable]: .map(map.compactMapValues(jsonValue))
    default: nil
    }
}

private func nativeMeta(_ meta: [String: QueryKeyPart]) -> QueryMeta {
    meta.mapValues(nativeValue)
}

private func nativeValue(_ part: QueryKeyPart) -> any Sendable {
    switch part {
    case .string(let s): s
    case .int(let i): i
    case .double(let d): d
    case .bool(let b): b
    case .null: QueryKeyPart.null
    case .list(let parts): parts.map(nativeValue)
    case .map(let map): map.mapValues(nativeValue)
    }
}

private struct EncodedState: Codable {
    var queries: [EncodedQuery]
    var mutations: [EncodedMutation]
}

private struct EncodedQuery: Codable {
    var queryKey: QueryKey
    var queryHash: String
    var queryType: QueryType
    var dehydratedAt: Int64
    var meta: [String: QueryKeyPart]?
    var state: EncodedQueryState
}

private struct EncodedQueryState: Codable {
    var data: QueryKeyPart?
    var dataUpdatedAt: Int64
    var error: String?
    var errorUpdatedAt: Int64
    var failureCount: Int
    var failureReason: String?
    var status: String
    var fetchStatus: String
    var isInvalidated: Bool
    var dataUpdateCount: Int
    var errorUpdateCount: Int

    init(_ state: AnyQueryState, data: QueryKeyPart?) {
        self.data = data
        dataUpdatedAt = state.dataUpdatedAt
        error = state.error.map { String(describing: $0) }
        errorUpdatedAt = state.errorUpdatedAt
        failureCount = state.failureCount
        failureReason = state.failureReason.map { String(describing: $0) }
        status = state.status.name
        fetchStatus = state.fetchStatus.name
        isInvalidated = state.isInvalidated
        dataUpdateCount = state.dataUpdateCount
        errorUpdateCount = state.errorUpdateCount
    }

    /// The state without its data (decoded separately).
    var anyState: AnyQueryState {
        var s = AnyQueryState()
        s.dataUpdatedAt = dataUpdatedAt
        s.error = error.map { PersistedError(message: $0) }
        s.errorUpdatedAt = errorUpdatedAt
        s.failureCount = failureCount
        s.failureReason = failureReason.map { PersistedError(message: $0) }
        s.status = QueryStatus(name: status)
        s.fetchStatus = FetchStatus(name: fetchStatus)
        s.isInvalidated = isInvalidated
        s.dataUpdateCount = dataUpdateCount
        s.errorUpdateCount = errorUpdateCount
        return s
    }
}

private struct EncodedMutation: Codable {
    var mutationKey: QueryKey?
    var scope: String?
    var meta: [String: QueryKeyPart]?
    var state: EncodedMutationState
}

private struct EncodedMutationState: Codable {
    var status: String
    var data: QueryKeyPart?
    var error: String?
    var variables: QueryKeyPart?
    var context: QueryKeyPart?
    var failureCount: Int
    var failureReason: String?
    var isPaused: Bool
    var submittedAt: Int64
}

extension QueryStatus {
    var name: String {
        switch self {
        case .pending: "pending"
        case .success: "success"
        case .error: "error"
        }
    }

    init(name: String) {
        switch name {
        case "success": self = .success
        case "error": self = .error
        default: self = .pending
        }
    }
}

extension FetchStatus {
    var name: String {
        switch self {
        case .fetching: "fetching"
        case .paused: "paused"
        case .idle: "idle"
        }
    }

    init(name: String) {
        switch name {
        case "fetching": self = .fetching
        case "paused": self = .paused
        default: self = .idle
        }
    }
}

extension MutationStatus {
    var name: String {
        switch self {
        case .idle: "idle"
        case .pending: "pending"
        case .success: "success"
        case .error: "error"
        }
    }

    init(name: String) {
        switch name {
        case "pending": self = .pending
        case "success": self = .success
        case "error": self = .error
        default: self = .idle
        }
    }
}

// MARK: Codable keys and pages

extension QueryKeyPart: Codable {
    /// Decodes a JSON value: string, integer, double, boolean, null, array or object.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let int = try? container.decode(Int.self) {
            self = .int(int)
        } else if let double = try? container.decode(Double.self) {
            self = .double(double)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let list = try? container.decode([QueryKeyPart].self) {
            self = .list(list)
        } else {
            self = .map(try container.decode([String: QueryKeyPart].self))
        }
    }

    /// Encodes the part as the matching JSON value.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .int(let i): try container.encode(i)
        case .double(let d): try container.encode(d)
        case .bool(let b): try container.encode(b)
        case .null: try container.encodeNil()
        case .list(let parts): try container.encode(parts)
        case .map(let map): try container.encode(map)
        }
    }
}

extension QueryKey: Codable {
    /// Decodes a JSON array of parts.
    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode([QueryKeyPart].self))
    }

    /// Encodes the key as a JSON array.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(parts)
    }
}

extension InfiniteData: Codable where Page: Codable, Param: Codable {
    private enum CodingKeys: String, CodingKey { case pages, pageParams }

    /// Decodes `{"pages": […], "pageParams": […]}`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            pages: try container.decode([Page].self, forKey: .pages),
            pageParams: try container.decode([Param].self, forKey: .pageParams)
        )
    }

    /// Encodes `{"pages": […], "pageParams": […]}`.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(pages, forKey: .pages)
        try container.encode(pageParams, forKey: .pageParams)
    }
}

// MARK: Built-in persisters

/// The text a `FilePersister` (or an `InMemoryPersister` with a codec) stores.
private struct PersistedEnvelope: Codable {
    var timestamp: Int64
    var buster: String
    var clientState: String
}

/// Keeps the snapshot in memory (tests, previews). With a `codec` it stores the encoded text, as a real
/// storage would, so a round trip goes through the codec.
public final class InMemoryPersister: Persister, @unchecked Sendable {
    private let lock = NSLock()
    private let codec: (any DehydratedStateCodec)?
    private var snapshot: PersistedClient?
    private var text: String?
    private var saves = 0

    /// Creates an empty persister.
    public init(codec: (any DehydratedStateCodec)? = nil) {
        self.codec = codec
    }

    /// Number of `persist` calls so far.
    public var persistCount: Int { lock.withLock { saves } }

    /// The stored text (only with a codec).
    public var storedText: String? { lock.withLock { text } }

    /// Saves `snapshot` (encoded with the codec, if any).
    public func persist(_ snapshot: PersistedClient) async throws {
        let encoded = try codec.map {
            try encodeEnvelope(snapshot, codec: $0)
        }
        lock.withLock {
            saves += 1
            if let encoded { text = encoded } else { self.snapshot = snapshot }
        }
    }

    /// The saved snapshot, or nil.
    public func restore() async throws -> PersistedClient? {
        let (stored, storedText) = lock.withLock { (snapshot, text) }
        if let codec, let storedText { return try decodeEnvelope(storedText, codec: codec) }
        return stored
    }

    /// Deletes the saved snapshot.
    public func remove() async throws {
        lock.withLock {
            snapshot = nil
            text = nil
        }
    }
}

/// Stores the snapshot as a text file (JSON envelope with the codec's text inside), written atomically.
public struct FilePersister: Persister {
    /// The file.
    public let url: URL
    private let codec: any DehydratedStateCodec

    /// Creates a persister for the file at `url` (its folder is created when needed).
    public init(url: URL, codec: any DehydratedStateCodec) {
        self.url = url
        self.codec = codec
    }

    /// Writes the snapshot.
    public func persist(_ snapshot: PersistedClient) async throws {
        let text = try encodeEnvelope(snapshot, codec: codec)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    /// Reads the snapshot, or nil when there is no file.
    public func restore() async throws -> PersistedClient? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
        return try decodeEnvelope(text, codec: codec)
    }

    /// Deletes the file.
    public func remove() async throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}

private func encodeEnvelope(_ snapshot: PersistedClient, codec: any DehydratedStateCodec) throws -> String {
    let envelope = PersistedEnvelope(
        timestamp: snapshot.timestamp, buster: snapshot.buster, clientState: try codec.encode(snapshot.clientState)
    )
    return String(decoding: try JSONEncoder().encode(envelope), as: UTF8.self)
}

private func decodeEnvelope(_ text: String, codec: any DehydratedStateCodec) throws -> PersistedClient {
    let envelope = try JSONDecoder().decode(PersistedEnvelope.self, from: Data(text.utf8))
    return PersistedClient(
        timestamp: envelope.timestamp, buster: envelope.buster, clientState: try codec.decode(envelope.clientState)
    )
}

// MARK: Persist client

/// The default `maxAge` of a persisted snapshot: 24 hours.
public let defaultPersistMaxAge = QueryDuration.minutes(24 * 60)

/// W5-06: restores `client` from `persister` (TanStack `persistQueryClientRestore`). A snapshot older than
/// `maxAge`, with another `buster`, or that fails to restore is removed instead of hydrated.
/// Returns true when a snapshot was hydrated.
@MainActor
@discardableResult
public func persistQueryClientRestore(
    _ client: QueryClient, persister: any Persister, maxAge: QueryDuration = defaultPersistMaxAge,
    buster: String = "", hydrateOptions: HydrateOptions = HydrateOptions()
) async -> Bool {
    do {
        guard let snapshot = try await persister.restore() else { return false }
        let expired = maxAge.milliseconds.map { client.clock.now() - snapshot.timestamp > $0 } ?? false
        if expired || snapshot.buster != buster {
            try? await persister.remove()
            return false
        }
        hydrate(client, snapshot.clientState, options: hydrateOptions)
        return true
    } catch {
        try? await persister.remove()
        return false
    }
}

/// W5-06: dehydrates `client` and saves it now (TanStack `persistQueryClientSave`).
@MainActor
public func persistQueryClientSave(
    _ client: QueryClient, persister: any Persister, buster: String = "",
    dehydrateOptions: DehydrateOptions = DehydrateOptions()
) async throws {
    let snapshot = PersistedClient(
        timestamp: client.clock.now(), buster: buster, clientState: dehydrate(client, options: dehydrateOptions)
    )
    try await persister.persist(snapshot)
}

/// W5-06: a running `persistQueryClient`: restoring first, then saving after cache changes until cancelled.
@MainActor
public final class PersistQueryClient {
    /// The client.
    public let client: QueryClient
    /// The storage.
    public let persister: any Persister
    /// The cache version.
    public let buster: String
    private let maxAge: QueryDuration
    private let throttle: QueryDuration
    private let dehydrateOptions: DehydrateOptions
    private let hydrateOptions: HydrateOptions
    private var subscriptions: [QuerySubscription] = []
    private var saveTask: Task<Void, Never>?
    private var restoreTask: Task<Bool, Never>?
    private var isCancelled = false

    init(
        client: QueryClient, persister: any Persister, maxAge: QueryDuration, buster: String,
        throttle: QueryDuration, dehydrateOptions: DehydrateOptions, hydrateOptions: HydrateOptions
    ) {
        self.client = client
        self.persister = persister
        self.maxAge = maxAge
        self.buster = buster
        self.throttle = throttle
        self.dehydrateOptions = dehydrateOptions
        self.hydrateOptions = hydrateOptions
    }

    func start() {
        client.isRestoring = true
        restoreTask = Task { [self] in
            let restored = await persistQueryClientRestore(
                client, persister: persister, maxAge: maxAge, buster: buster, hydrateOptions: hydrateOptions
            )
            client.isRestoring = false
            if !isCancelled { subscribe() }
            return restored
        }
    }

    /// Waits until the restore has finished; true when a snapshot was hydrated.
    @discardableResult
    public func restored() async -> Bool {
        await restoreTask?.value ?? false
    }

    /// True while a throttled save is waiting.
    public var hasPendingSave: Bool { saveTask != nil }

    /// Saves now (a waiting throttled save is replaced).
    public func save() async {
        saveTask?.cancel()
        saveTask = nil
        try? await persistQueryClientSave(
            client, persister: persister, buster: buster, dehydrateOptions: dehydrateOptions
        )
    }

    /// Stops saving (the stored snapshot is kept).
    public func cancel() {
        isCancelled = true
        subscriptions.forEach { $0.cancel() }
        subscriptions = []
        saveTask?.cancel()
        saveTask = nil
    }

    private func subscribe() {
        subscriptions = [
            client.queryCache.subscribe { [weak self] (event: QueryCacheEvent) in
                switch event.kind {
                case .added, .removed, .updated: self?.scheduleSave()
                default: break
                }
            },
            client.mutationCache.subscribe { [weak self] (event: MutationCacheEvent) in
                switch event.kind {
                case .added, .removed, .updated: self?.scheduleSave()
                default: break
                }
            },
        ]
    }

    /// Saves once per `throttle` window, with the cache as it is at the end of the window.
    private func scheduleSave() {
        guard saveTask == nil, !isCancelled else { return }
        let clock = client.clock
        let ms = throttle.milliseconds ?? 0
        saveTask = Task { [weak self] in
            do { try await clock.sleepHousekeeping(milliseconds: ms) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.saveTask = nil
            try? await persistQueryClientSave(
                self.client, persister: self.persister, buster: self.buster, dehydrateOptions: self.dehydrateOptions
            )
        }
    }
}

/// W5-06: persists `client` with `persister` (TanStack `persistQueryClient`). It sets `client.isRestoring`, restores
/// the saved snapshot (discarding one older than `maxAge` or with another `buster`), then saves after every cache
/// change, at most once per `throttle` (default 1 s). Cancel the returned handle to stop saving.
///
/// ```swift
/// var codec = JSONDehydratedStateCodec()
/// codec.register(["todos"], as: [Todo].self)
/// let persisted = persistQueryClient(client, persister: FilePersister(url: cacheURL, codec: codec), buster: "v2")
/// await persisted.restored()
/// ```
@MainActor
@discardableResult
public func persistQueryClient(
    _ client: QueryClient,
    persister: any Persister,
    maxAge: QueryDuration = defaultPersistMaxAge,
    buster: String = "",
    throttle: QueryDuration = .seconds(1),
    dehydrateOptions: DehydrateOptions = DehydrateOptions(),
    hydrateOptions: HydrateOptions = HydrateOptions()
) -> PersistQueryClient {
    let persist = PersistQueryClient(
        client: client, persister: persister, maxAge: maxAge, buster: buster, throttle: throttle,
        dehydrateOptions: dehydrateOptions, hydrateOptions: hydrateOptions
    )
    persist.start()
    return persist
}

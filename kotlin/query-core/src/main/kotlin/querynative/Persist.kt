package querynative

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.DisposableHandle
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Duration
import kotlin.time.Duration.Companion.hours
import kotlin.time.Duration.Companion.seconds

/**
 * The `persister` query option (W5-04): wraps the query function to read from or write to storage. It gets the query
 * function, the context and the query, and returns the data:
 * `persister = { queryFn, context, query -> storage.read(query.queryHash) ?: queryFn(context).also { storage.write(query.queryHash, it) } }`.
 * With a persister `networkMode` defaults to [NetworkMode.OfflineFirst].
 */
public typealias QueryPersister<T> = suspend (
    queryFn: suspend (QueryFunctionContext) -> T,
    context: QueryFunctionContext,
    query: Query<T>,
) -> T

/** What a [Persister] stores (W5-06): the snapshot, when it was taken and the app's cache version ([buster]). */
public data class PersistedClient(
    /** Clock time (ms) the snapshot was taken. */
    val timestamp: Long,
    /** The cache version it was taken with; a different version discards it on restore. */
    val buster: String,
    /** The snapshot. */
    val clientState: DehydratedState,
)

/** Storage for one [PersistedClient] (W5-06). Built in: [InMemoryPersister] and [FilePersister]. */
public interface Persister {
    /** Stores [snapshot], replacing any earlier one. */
    public suspend fun persist(snapshot: PersistedClient)

    /** The stored snapshot, or null when there is none. */
    public suspend fun restore(): PersistedClient?

    /** Deletes the stored snapshot. */
    public suspend fun remove()
}

/**
 * Turns a [DehydratedState] into text and back (W5-06). The library does not know the app's data types, so the app
 * gives one; [JsonDehydratedStateCodec] covers JSON-like data.
 */
public interface DehydratedStateCodec {
    /** [state] as text. */
    public fun encode(state: DehydratedState): String

    /** The state [text] holds; throws when it cannot be read. */
    public fun decode(text: String): DehydratedState
}

/**
 * Keeps the snapshot in memory (W5-06), for tests and for caches that only need to survive a screen. With a [codec]
 * the snapshot is stored as text, so a round trip checks the codec.
 */
public class InMemoryPersister(private val codec: DehydratedStateCodec? = null) : Persister {
    private class Stored(val timestamp: Long, val buster: String, val state: DehydratedState?, val text: String?)

    @Volatile
    private var stored: Stored? = null

    /** Number of [persist] calls so far. */
    @Volatile
    public var persistCount: Int = 0
        private set

    override suspend fun persist(snapshot: PersistedClient) {
        stored = if (codec != null) {
            Stored(snapshot.timestamp, snapshot.buster, null, codec.encode(snapshot.clientState))
        } else {
            Stored(snapshot.timestamp, snapshot.buster, snapshot.clientState, null)
        }
        persistCount++
    }

    override suspend fun restore(): PersistedClient? {
        val s = stored ?: return null
        val state = s.state ?: checkNotNull(codec).decode(checkNotNull(s.text))
        return PersistedClient(s.timestamp, s.buster, state)
    }

    override suspend fun remove() {
        stored = null
    }
}

/**
 * Stores the snapshot in [file] as text (W5-06): a header line with the timestamp and the buster, then the state from
 * [codec]. Writes go to a temporary file that then replaces [file], so a crash never leaves half a snapshot. File work
 * runs on [dispatcher].
 */
public class FilePersister(
    private val file: File,
    private val codec: DehydratedStateCodec,
    private val dispatcher: CoroutineDispatcher = Dispatchers.IO,
) : Persister {
    override suspend fun persist(snapshot: PersistedClient): Unit = withContext(dispatcher) {
        val text = buildString {
            append(HEADER).append(' ').append(snapshot.timestamp).append(' ').append(snapshot.buster.length).append('\n')
            append(snapshot.buster).append('\n')
            append(codec.encode(snapshot.clientState))
        }
        file.absoluteFile.parentFile?.mkdirs()
        val temp = File(file.absoluteFile.parentFile, file.name + ".tmp")
        temp.writeText(text)
        if (!temp.renameTo(file)) {
            file.delete()
            if (!temp.renameTo(file)) throw IOException("Cannot write $file")
        }
    }

    override suspend fun restore(): PersistedClient? = withContext(dispatcher) {
        if (!file.exists()) return@withContext null
        val text = file.readText()
        val headerEnd = text.indexOf('\n')
        require(headerEnd > 0) { "Not a persisted query cache: $file" }
        val header = text.substring(0, headerEnd).split(' ')
        require(header.size == 3 && header[0] == HEADER) { "Not a persisted query cache: $file" }
        val timestamp = header[1].toLong()
        val busterStart = headerEnd + 1
        val busterEnd = busterStart + header[2].toInt()
        require(busterEnd < text.length && text[busterEnd] == '\n') { "Damaged persisted query cache: $file" }
        PersistedClient(timestamp, text.substring(busterStart, busterEnd), codec.decode(text.substring(busterEnd + 1)))
    }

    override suspend fun remove(): Unit = withContext(dispatcher) {
        file.delete()
        Unit
    }

    private companion object {
        const val HEADER = "tanstack-query-native/1"
    }
}

/**
 * Restores [client] from [persister] once (W5-06, TanStack `persistQueryClientRestore`). A snapshot older than [maxAge]
 * or taken with another [buster] is deleted instead. A snapshot that cannot be read is deleted and the error is
 * thrown. Returns true when a snapshot was hydrated.
 */
public suspend fun persistQueryClientRestore(
    client: QueryClient,
    persister: Persister,
    maxAge: Duration = 24.hours,
    buster: String = "",
    hydrateOptions: HydrateOptions? = null,
): Boolean {
    val found: PersistedClient? = try {
        persister.restore()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Throwable) {
        persister.remove()
        throw e
    }
    val snapshot = found ?: return false
    val expired = client.clock.now() - snapshot.timestamp > maxAge.inWholeMilliseconds
    if (expired || snapshot.buster != buster) {
        persister.remove()
        return false
    }
    hydrate(client, snapshot.clientState, hydrateOptions)
    return true
}

/** Saves a snapshot of [client] to [persister] now (W5-06, TanStack `persistQueryClientSave`). */
public suspend fun persistQueryClientSave(
    client: QueryClient,
    persister: Persister,
    buster: String = "",
    dehydrateOptions: DehydrateOptions? = null,
) {
    persister.persist(PersistedClient(client.clock.now(), buster, dehydrate(client, dehydrateOptions)))
}

/**
 * Saves [client] to [persister] after every cache change (a query or mutation added, removed or updated), at most
 * once per [throttle]: the first change starts the wait and the save takes the cache as it is then (W5-06). Save
 * errors go to the client's error handler. Dispose the handle to stop.
 */
public fun persistQueryClientSubscribe(
    client: QueryClient,
    persister: Persister,
    buster: String = "",
    dehydrateOptions: DehydrateOptions? = null,
    throttle: Duration = 1.seconds,
): DisposableHandle {
    val saver = ThrottledSaver(client, throttle) { persistQueryClientSave(client, persister, buster, dehydrateOptions) }
    val queries = client.queryCache.subscribe { event ->
        if (event is QueryCacheEvent.Added || event is QueryCacheEvent.Removed || event is QueryCacheEvent.Updated) saver.request()
    }
    val mutations = client.mutationCache.subscribe { event ->
        if (event is MutationCacheEvent.Added || event is MutationCacheEvent.Removed || event is MutationCacheEvent.Updated) {
            saver.request()
        }
    }
    return DisposableHandle {
        queries.dispose()
        mutations.dispose()
        saver.stop()
    }
}

/** What [persistQueryClient] returns: wait for the restore with [restored], stop saving with [unsubscribe]. */
public class PersistQueryClientHandle internal constructor(
    /** Completes when the restore ended: true when a snapshot was hydrated; fails with the restore error. */
    public val restored: Deferred<Boolean>,
    private val onUnsubscribe: () -> Unit,
) {
    /** Stops saving (and, if the restore still runs, the subscription that would follow it). */
    public fun unsubscribe(): Unit = onUnsubscribe()
}

/**
 * Persists [client] (W5-06, TanStack `persistQueryClient`): restores the snapshot from [persister] (see
 * [persistQueryClientRestore]) with [QueryClient.isRestoring] set, so observers wait for it (W5-05); then saves after
 * cache changes, at most once per [throttle]. A restore error is reported to the client's error handler and saving
 * starts anyway. Restored paused mutations run with [QueryClient.resumePausedMutations] or on reconnect.
 *
 * ```
 * val persister = FilePersister(File(context.filesDir, "query-cache.json"), JsonDehydratedStateCodec())
 * val handle = persistQueryClient(client, persister, maxAge = 24.hours, buster = BuildConfig.VERSION_NAME)
 * handle.restored.await(); client.resumePausedMutations()
 * ```
 */
public fun persistQueryClient(
    client: QueryClient,
    persister: Persister,
    maxAge: Duration = 24.hours,
    buster: String = "",
    hydrateOptions: HydrateOptions? = null,
    dehydrateOptions: DehydrateOptions? = null,
    throttle: Duration = 1.seconds,
): PersistQueryClientHandle {
    val lock = Any()
    var unsubscribed = false
    var subscription: DisposableHandle? = null
    val restored = CompletableDeferred<Boolean>()
    client.beginRestoring() // at once, so observers created right after this call already wait
    client.scope.launch {
        try {
            restored.complete(persistQueryClientRestore(client, persister, maxAge, buster, hydrateOptions))
        } catch (e: CancellationException) {
            restored.completeExceptionally(e)
            throw e
        } catch (e: Throwable) {
            restored.completeExceptionally(e)
            client.errorHandler(e)
        } finally {
            client.endRestoring()
        }
        val handle = persistQueryClientSubscribe(client, persister, buster, dehydrateOptions, throttle)
        val keep = synchronized(lock) {
            if (!unsubscribed) subscription = handle
            !unsubscribed
        }
        if (!keep) handle.dispose()
    }
    return PersistQueryClientHandle(restored) {
        val handle = synchronized(lock) {
            unsubscribed = true
            subscription.also { subscription = null }
        }
        handle?.dispose()
    }
}

/** Runs [save] at most once per [throttle]: the first request starts the wait, later ones join it (TanStack throttle). */
private class ThrottledSaver(
    private val client: QueryClient,
    private val throttle: Duration,
    private val save: suspend () -> Unit,
) {
    private val lock = Any()
    private val mutex = Mutex()
    private var job: Job? = null
    private var stopped = false

    fun request() {
        synchronized(lock) {
            if (stopped || job != null) return
            job = client.scope.launch {
                client.clock.sleep(throttle.inWholeMilliseconds)
                synchronized(lock) { job = null }
                try {
                    mutex.withLock { save() }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    client.errorHandler(e)
                }
            }
        }
    }

    fun stop() {
        val running = synchronized(lock) {
            stopped = true
            job.also { job = null }
        }
        running?.cancel()
    }
}

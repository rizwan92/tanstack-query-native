package querynative

/**
 * An ordered list of parts that names one cache entry, e.g. `queryKeyOf("activity", 42)`.
 *
 * Allowed parts: `String`, integers (stored as `Long`), `Float`/`Double` (stored as `Double`), `Boolean`,
 * `null`, a `List` of parts and a `Map<String, part>`. Map parts compare by content, so key order does not matter.
 */
public class QueryKey(vararg parts: Any?) {

    /** The normalized parts of this key. */
    public val parts: List<Any?> = parts.map(::normalizePart)

    /** Number of parts. */
    public val size: Int get() = parts.size

    /** True when this key starts with every part of [prefix] (prefix match, SPEC §2). */
    public fun startsWith(prefix: QueryKey): Boolean =
        prefix.parts.size <= parts.size && parts.subList(0, prefix.parts.size) == prefix.parts

    /** Matches [filterKey] by prefix, or by equality when [exact] is true. */
    public fun matches(filterKey: QueryKey, exact: Boolean = false): Boolean =
        if (exact) this == filterKey else startsWith(filterKey)

    /** A new key with [part] appended. */
    public operator fun plus(part: Any?): QueryKey = QueryKey(*(parts + listOf(part)).toTypedArray())

    override fun equals(other: Any?): Boolean = other is QueryKey && other.parts == parts

    override fun hashCode(): Int = parts.hashCode()

    override fun toString(): String = parts.toString()
}

/** Builds a [QueryKey] from its parts. */
public fun queryKeyOf(vararg parts: Any?): QueryKey = QueryKey(*parts)

private fun normalizePart(part: Any?): Any? = when (part) {
    null, is String, is Boolean, is Long, is Double -> part
    is Int -> part.toLong()
    is Short -> part.toLong()
    is Byte -> part.toLong()
    is Float -> part.toDouble()
    is QueryKey -> part.parts
    is List<*> -> part.map(::normalizePart)
    is Map<*, *> -> part.entries.associate { (k, v) ->
        require(k is String) { "QueryKey map parts need String keys, got ${k?.let { it::class.simpleName }}" }
        k to normalizePart(v)
    }
    else -> throw IllegalArgumentException(
        "Unsupported QueryKey part ${part::class.simpleName}: use String, number, Boolean, null, List or Map<String, *>",
    )
}

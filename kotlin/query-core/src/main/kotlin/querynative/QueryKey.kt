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

    /**
     * Matches [filterKey] by deep partial match (D18), or by equality when [exact] is true. Each filter part must
     * match the part at the same position; a map part matches when every entry of the filter map matches (the key's
     * map may have more entries); a list part matches element by element (the key's list may be longer).
     */
    public fun matches(filterKey: QueryKey, exact: Boolean = false): Boolean =
        if (exact) this == filterKey else partialMatch(parts, filterKey.parts)

    /** A new key with [part] appended. */
    public operator fun plus(part: Any?): QueryKey = QueryKey(*(parts + listOf(part)).toTypedArray())

    override fun equals(other: Any?): Boolean = other is QueryKey && other.parts == parts

    override fun hashCode(): Int = parts.hashCode()

    override fun toString(): String = parts.toString()
}

/** Builds a [QueryKey] from its parts. */
public fun queryKeyOf(vararg parts: Any?): QueryKey = QueryKey(*parts)

/**
 * The default [Query.queryHash] of [queryKey] (W2-14): a stable JSON-like string where map entries are sorted by
 * key, e.g. `["todos",{"done":false,"page":1}]`. Equal keys give equal hashes.
 */
public fun hashQueryKey(queryKey: QueryKey): String = buildString { appendHash(queryKey.parts) }

private fun StringBuilder.appendHash(part: Any?) {
    when (part) {
        null -> append("null")
        is String -> appendJsonString(part)
        is List<*> -> {
            append('[')
            part.forEachIndexed { i, item ->
                if (i > 0) append(',')
                appendHash(item)
            }
            append(']')
        }
        is Map<*, *> -> {
            append('{')
            part.entries.sortedBy { it.key as String }.forEachIndexed { i, (k, v) ->
                if (i > 0) append(',')
                appendJsonString(k as String)
                append(':')
                appendHash(v)
            }
            append('}')
        }
        else -> append(part.toString())
    }
}

private fun StringBuilder.appendJsonString(value: String) {
    append('"')
    for (c in value) {
        when {
            c == '"' -> append("\\\"")
            c == '\\' -> append("\\\\")
            c < ' ' -> append("\\u").append(c.code.toString(16).padStart(4, '0'))
            else -> append(c)
        }
    }
    append('"')
}

/** D18: [filter] is a deep partial of [value]. */
internal fun partialMatch(value: Any?, filter: Any?): Boolean = when {
    value == filter -> true
    value is Map<*, *> && filter is Map<*, *> ->
        filter.all { (k, v) -> value.containsKey(k) && partialMatch(value[k], v) }
    value is List<*> && filter is List<*> ->
        filter.size <= value.size && filter.indices.all { partialMatch(value[it], filter[it]) }
    else -> false
}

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

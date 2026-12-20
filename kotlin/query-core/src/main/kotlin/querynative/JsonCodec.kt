package querynative

/** An error read back from a persisted snapshot (W5-06): only its message survives the round trip. */
public class RestoredError(message: String?) : Exception(message)

/**
 * A [DehydratedStateCodec] that writes JSON (W5-06). Keys, states and `meta` are written as they are; they must be
 * JSON-like (`String`, numbers, `Boolean`, null, `List`, `Map<String, *>`). Query data and mutation variables, data
 * and context go through [encodeValue] on the way out and [decodeValue] on the way back, with the query or mutation
 * key, so the app maps its own types to JSON-like values. Infinite-query data is written as its pages (each through
 * [encodeValue]) and page params. `Unit` values round-trip as they are. Errors keep only their message ([RestoredError]).
 *
 * ```
 * JsonDehydratedStateCodec(
 *     encodeValue = { value, _ -> if (value is Todo) mapOf("id" to value.id, "title" to value.title) else value },
 *     decodeValue = { value, key -> if (key?.parts?.first() == "todo") (value as Map<*, *>).toTodo() else value },
 * )
 * ```
 */
public class JsonDehydratedStateCodec(
    private val encodeValue: (value: Any, key: QueryKey?) -> Any? = { value, _ -> value },
    private val decodeValue: (value: Any, key: QueryKey?) -> Any = { value, _ -> value },
) : DehydratedStateCodec {

    override fun encode(state: DehydratedState): String = buildString {
        appendJson(
            mapOf(
                "queries" to state.queries.map(::queryToJson),
                "mutations" to state.mutations.map(::mutationToJson),
            ),
        )
    }

    override fun decode(text: String): DehydratedState {
        val root = JsonReader(text).readDocument() as Map<*, *>
        return DehydratedState(
            queries = (root["queries"] as List<*>).map { queryFromJson(it as Map<*, *>) },
            mutations = (root["mutations"] as List<*>).map { mutationFromJson(it as Map<*, *>) },
        )
    }

    // `Unit` (common mutation variables and context) is written as a marker object and read back as `Unit`.
    private fun encode(value: Any?, key: QueryKey?): Any? = when (value) {
        null -> null
        Unit -> UNIT_MARKER
        else -> encodeValue(value, key)
    }

    private fun decode(value: Any?, key: QueryKey?): Any? = when (value) {
        null -> null
        UNIT_MARKER -> Unit
        else -> decodeValue(value, key)
    }

    private fun queryToJson(q: DehydratedQuery): Map<String, Any?> {
        val s = q.state
        val data = s.data?.let { data ->
            if (data is InfiniteData<*, *>) {
                mapOf("pages" to data.pages.map { encode(it, q.queryKey) }, "pageParams" to data.pageParams)
            } else {
                encode(data, q.queryKey)
            }
        }
        return mapOf(
            "queryKey" to q.queryKey.parts,
            "queryHash" to q.queryHash,
            "meta" to q.meta,
            "queryType" to q.queryType.name,
            "dehydratedAt" to q.dehydratedAt,
            "state" to mapOf(
                "data" to data,
                "dataUpdatedAt" to s.dataUpdatedAt,
                "dataUpdateCount" to s.dataUpdateCount,
                "error" to errorToJson(s.error),
                "errorUpdatedAt" to s.errorUpdatedAt,
                "errorUpdateCount" to s.errorUpdateCount,
                "failureCount" to s.failureCount,
                "failureReason" to errorToJson(s.failureReason),
                "status" to s.status.name,
                "fetchStatus" to s.fetchStatus.name,
                "isInvalidated" to s.isInvalidated,
                "fetchDirection" to s.fetchDirection?.name,
            ),
        )
    }

    private fun queryFromJson(m: Map<*, *>): DehydratedQuery {
        val key = keyFromJson(m["queryKey"])!!
        val type = QueryType.valueOf(m["queryType"] as String)
        val s = m["state"] as Map<*, *>
        val rawData = s["data"]
        val data: Any? = if (type == QueryType.Infinite && rawData is Map<*, *>) {
            InfiniteData((rawData["pages"] as List<*>).map { decode(it, key) }, rawData["pageParams"] as List<*>)
        } else {
            decode(rawData, key)
        }
        return DehydratedQuery(
            queryKey = key,
            queryHash = m["queryHash"] as String,
            state = QueryState(
                data = data,
                dataUpdatedAt = s.long("dataUpdatedAt"),
                dataUpdateCount = s.long("dataUpdateCount").toInt(),
                error = errorFromJson(s["error"]),
                errorUpdatedAt = s.long("errorUpdatedAt"),
                errorUpdateCount = s.long("errorUpdateCount").toInt(),
                failureCount = s.long("failureCount").toInt(),
                failureReason = errorFromJson(s["failureReason"]),
                status = QueryStatus.valueOf(s["status"] as String),
                fetchStatus = FetchStatus.valueOf(s["fetchStatus"] as String),
                isInvalidated = s["isInvalidated"] as Boolean,
                fetchDirection = (s["fetchDirection"] as String?)?.let(FetchDirection::valueOf),
            ),
            meta = metaFromJson(m["meta"]),
            queryType = type,
            dehydratedAt = m.long("dehydratedAt"),
        )
    }

    private fun mutationToJson(d: DehydratedMutation): Map<String, Any?> {
        val s = d.state
        return mapOf(
            "mutationKey" to d.mutationKey?.parts,
            "meta" to d.meta,
            "scope" to d.scope,
            "state" to mapOf(
                "status" to s.status.name,
                "data" to encode(s.data, d.mutationKey),
                "error" to errorToJson(s.error),
                "variables" to encode(s.variables, d.mutationKey),
                "context" to encode(s.context, d.mutationKey),
                "failureCount" to s.failureCount,
                "failureReason" to errorToJson(s.failureReason),
                "isPaused" to s.isPaused,
                "submittedAt" to s.submittedAt,
            ),
        )
    }

    private fun mutationFromJson(m: Map<*, *>): DehydratedMutation {
        val key = keyFromJson(m["mutationKey"])
        val s = m["state"] as Map<*, *>
        return DehydratedMutation(
            mutationKey = key,
            state = MutationState(
                status = MutationStatus.valueOf(s["status"] as String),
                data = decode(s["data"], key),
                error = errorFromJson(s["error"]),
                variables = decode(s["variables"], key),
                context = decode(s["context"], key),
                failureCount = s.long("failureCount").toInt(),
                failureReason = errorFromJson(s["failureReason"]),
                isPaused = s["isPaused"] as Boolean,
                submittedAt = s.long("submittedAt"),
            ),
            meta = metaFromJson(m["meta"]),
            scope = m["scope"] as String?,
        )
    }

    private fun keyFromJson(value: Any?): QueryKey? = (value as List<*>?)?.let { QueryKey(*it.toTypedArray()) }

    @Suppress("UNCHECKED_CAST")
    private fun metaFromJson(value: Any?): QueryMeta? = value as Map<String, Any?>?

    private fun errorToJson(error: Throwable?): Map<String, Any?>? = error?.let { mapOf("message" to it.message) }

    private fun errorFromJson(value: Any?): Throwable? = (value as Map<*, *>?)?.let { RestoredError(it["message"] as String?) }

    private fun Map<*, *>.long(name: String): Long = (this[name] as Number).toLong()

    private companion object {
        val UNIT_MARKER: Map<String, Any?> = mapOf("kotlin.Unit" to true)
    }
}

/** Writes a JSON-like value; anything else is a programmer error (map it with `encodeValue`). */
internal fun StringBuilder.appendJson(value: Any?) {
    when (value) {
        null -> append("null")
        is String -> appendJsonText(value)
        is Boolean -> append(value)
        is Int, is Long, is Short, is Byte -> append(value)
        is Float, is Double -> {
            val d = (value as Number).toDouble()
            require(d.isFinite()) { "JSON cannot hold $d" }
            val text = d.toString()
            append(text)
            if (text.none { it == '.' || it == 'E' || it == 'e' }) append(".0")
        }
        is List<*> -> {
            append('[')
            value.forEachIndexed { i, item ->
                if (i > 0) append(',')
                appendJson(item)
            }
            append(']')
        }
        is Map<*, *> -> {
            append('{')
            value.entries.forEachIndexed { i, (k, v) ->
                require(k is String) { "JSON object keys must be String, got $k" }
                if (i > 0) append(',')
                appendJsonText(k)
                append(':')
                appendJson(v)
            }
            append('}')
        }
        else -> throw IllegalArgumentException(
            "${value::class.simpleName} is not JSON-like: map it to String, number, Boolean, null, List or Map in encodeValue",
        )
    }
}

private fun StringBuilder.appendJsonText(value: String) {
    append('"')
    for (c in value) {
        when {
            c == '"' -> append("\\\"")
            c == '\\' -> append("\\\\")
            c == '\n' -> append("\\n")
            c < ' ' -> append("\\u").append(c.code.toString(16).padStart(4, '0'))
            else -> append(c)
        }
    }
    append('"')
}

/** Reads JSON: objects become `Map<String, Any?>` (in order), arrays `List`, integers `Long`, other numbers `Double`. */
internal class JsonReader(private val text: String) {
    private var i = 0

    fun readDocument(): Any? {
        val value = readValue()
        skipSpace()
        require(i == text.length) { "Unexpected text at $i" }
        return value
    }

    private fun skipSpace() {
        while (i < text.length && text[i].isWhitespace()) i++
    }

    private fun expect(c: Char) {
        skipSpace()
        require(i < text.length && text[i] == c) { "Expected '$c' at $i" }
        i++
    }

    private fun readValue(): Any? {
        skipSpace()
        require(i < text.length) { "Unexpected end of JSON" }
        return when (val c = text[i]) {
            '{' -> readObject()
            '[' -> readArray()
            '"' -> readString()
            't' -> literal("true", true)
            'f' -> literal("false", false)
            'n' -> literal("null", null)
            else -> if (c == '-' || c.isDigit()) readNumber() else throw IllegalArgumentException("Unexpected '$c' at $i")
        }
    }

    private fun literal(word: String, value: Any?): Any? {
        require(text.startsWith(word, i)) { "Expected $word at $i" }
        i += word.length
        return value
    }

    private fun readObject(): Map<String, Any?> {
        expect('{')
        val map = LinkedHashMap<String, Any?>()
        skipSpace()
        if (text[i] == '}') {
            i++
            return map
        }
        while (true) {
            skipSpace()
            val key = readString()
            expect(':')
            map[key] = readValue()
            skipSpace()
            if (text[i] == ',') {
                i++
            } else {
                expect('}')
                return map
            }
        }
    }

    private fun readArray(): List<Any?> {
        expect('[')
        val list = mutableListOf<Any?>()
        skipSpace()
        if (text[i] == ']') {
            i++
            return list
        }
        while (true) {
            list += readValue()
            skipSpace()
            if (text[i] == ',') {
                i++
            } else {
                expect(']')
                return list
            }
        }
    }

    private fun readString(): String {
        expect('"')
        val sb = StringBuilder()
        while (true) {
            require(i < text.length) { "Unterminated string" }
            val c = text[i++]
            when (c) {
                '"' -> return sb.toString()
                '\\' -> {
                    when (val e = text[i++]) {
                        '"', '\\', '/' -> sb.append(e)
                        'n' -> sb.append('\n')
                        't' -> sb.append('\t')
                        'r' -> sb.append('\r')
                        'b' -> sb.append('\b')
                        'f' -> sb.append('\u000C')
                        'u' -> {
                            sb.append(text.substring(i, i + 4).toInt(16).toChar())
                            i += 4
                        }
                        else -> throw IllegalArgumentException("Bad escape \\$e")
                    }
                }
                else -> sb.append(c)
            }
        }
    }

    private fun readNumber(): Any {
        val start = i
        while (i < text.length && (text[i].isDigit() || text[i] in "+-.eE")) i++
        val number = text.substring(start, i)
        return if (number.any { it == '.' || it == 'e' || it == 'E' }) number.toDouble() else number.toLong()
    }
}

package querynative

/**
 * Structural sharing (W2-13, TanStack `replaceEqualDeep`): returns [prev] when [next] equals it, so an unchanged
 * result keeps its old instance. Standard lists and `String`-keyed maps that differ are rebuilt from [next], reusing
 * every element of [prev] that is equal, so unchanged parts keep their identity. Any other value is compared with
 * `==` as a whole.
 */
@Suppress("UNCHECKED_CAST")
public fun <T> replaceEqualDeep(prev: Any?, next: T): T = replaceDeep(prev, next) as T

private fun replaceDeep(prev: Any?, next: Any?): Any? {
    if (prev === next) return prev
    return when {
        prev is List<*> && next is List<*> && isPlainList(next) -> {
            val copy = ArrayList<Any?>(next.size)
            var equalItems = 0
            next.forEachIndexed { i, item ->
                val shared = if (i < prev.size) replaceDeep(prev[i], item) else item
                if (i < prev.size && shared === prev[i]) equalItems++
                copy += shared
            }
            if (prev.size == next.size && equalItems == prev.size) prev else copy
        }
        prev is Map<*, *> && next is Map<*, *> && isPlainMap(next) -> {
            val copy = LinkedHashMap<Any?, Any?>(next.size)
            var equalItems = 0
            next.forEach { (k, v) ->
                val shared = if (prev.containsKey(k)) replaceDeep(prev[k], v) else v
                if (prev.containsKey(k) && shared === prev[k]) equalItems++
                copy[k] = shared
            }
            if (prev.size == next.size && equalItems == prev.size) prev else copy
        }
        prev == next -> prev
        else -> next
    }
}

/** Only standard collections are rebuilt (as `ArrayList`/`LinkedHashMap`), so the copy has the type callers expect. */
private fun isPlainList(value: List<*>): Boolean = value.javaClass.name.let {
    it == "java.util.ArrayList" || STANDARD_PREFIXES.any(it::startsWith) || it.startsWith("java.util.Arrays$")
}

private fun isPlainMap(value: Map<*, *>): Boolean = value.javaClass.name.let {
    it == "java.util.LinkedHashMap" || it == "java.util.HashMap" || STANDARD_PREFIXES.any(it::startsWith)
}

private val STANDARD_PREFIXES = listOf("kotlin.collections.", "java.util.Collections$", "java.util.ImmutableCollections$")

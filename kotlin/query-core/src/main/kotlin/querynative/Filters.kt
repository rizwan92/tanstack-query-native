package querynative

/** Which queries a filter keeps by activity. */
public enum class QueryTypeFilter {
    /** Queries with at least one enabled observer. */
    Active,

    /** Queries without an enabled observer. */
    Inactive,

    /** Every query. */
    All,
}

/** Which matching queries `invalidateQueries` refetches. */
public enum class RefetchType {
    /** Active queries only (the default). */
    Active,

    /** Inactive queries only. */
    Inactive,

    /** Active and inactive. */
    All,

    /** Mark invalidated only. */
    None,
}

/** Selects queries; every given condition must hold (SPEC B31). */
public data class QueryFilters(
    /** Key to match: prefix by default, equality with [exact]. Null = every key. */
    val queryKey: QueryKey? = null,
    /** Match [queryKey] exactly; null = prefix match (`QueryCache.find` treats null as exact, like TanStack). */
    val exact: Boolean? = null,
    /** Active, inactive or all. */
    val type: QueryTypeFilter = QueryTypeFilter.All,
    /** Only stale (true) or only fresh (false) queries; null = both. */
    val stale: Boolean? = null,
    /** Only queries with this fetch status. */
    val fetchStatus: FetchStatus? = null,
    /** Any extra condition. */
    val predicate: ((Query<*>) -> Boolean)? = null,
) {
    /** True when [query] passes every condition. */
    public fun matches(query: Query<*>): Boolean {
        if (queryKey != null && !query.queryKey.matches(queryKey, exact == true)) return false
        when (type) {
            QueryTypeFilter.Active -> if (!query.isActive()) return false
            QueryTypeFilter.Inactive -> if (query.isActive()) return false
            QueryTypeFilter.All -> Unit
        }
        if (stale != null && query.isStale() != stale) return false
        if (fetchStatus != null && query.state.value.fetchStatus != fetchStatus) return false
        return predicate?.invoke(query) ?: true
    }
}

/** Selects mutations; every given condition must hold. */
public data class MutationFilters(
    /** Mutation key to match: prefix by default, equality with [exact]. */
    val mutationKey: QueryKey? = null,
    /** Match [mutationKey] exactly; null = prefix match (`MutationCache.find` treats null as exact). */
    val exact: Boolean? = null,
    /** Only mutations with this status. */
    val status: MutationStatus? = null,
    /** Any extra condition. */
    val predicate: ((Mutation<*, *, *>) -> Boolean)? = null,
) {
    /** True when [mutation] passes every condition. */
    public fun matches(mutation: Mutation<*, *, *>): Boolean {
        if (mutationKey != null) {
            val key = mutation.mutationKey ?: return false
            if (!key.matches(mutationKey, exact == true)) return false
        }
        if (status != null && mutation.state.value.status != status) return false
        return predicate?.invoke(mutation) ?: true
    }
}

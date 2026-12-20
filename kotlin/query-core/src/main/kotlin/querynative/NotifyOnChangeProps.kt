package querynative

/** A property of [QueryResult], for [NotifyOnChangeProps] (W3-14). */
public enum class QueryResultProperty(internal val read: (QueryResult<*>) -> Any?) {
    /** [QueryResult.data]. */
    Data({ it.data }),

    /** [QueryResult.error]. */
    Error({ it.error }),

    /** [QueryResult.status]. */
    Status({ it.status }),

    /** [QueryResult.fetchStatus]. */
    FetchStatus({ it.fetchStatus }),

    /** [QueryResult.dataUpdatedAt]. */
    DataUpdatedAt({ it.dataUpdatedAt }),

    /** [QueryResult.errorUpdatedAt]. */
    ErrorUpdatedAt({ it.errorUpdatedAt }),

    /** [QueryResult.failureCount]. */
    FailureCount({ it.failureCount }),

    /** [QueryResult.failureReason]. */
    FailureReason({ it.failureReason }),

    /** [QueryResult.isPlaceholderData]. */
    IsPlaceholderData({ it.isPlaceholderData }),

    /** [QueryResult.isStale]. */
    IsStale({ it.isStale }),

    /** [QueryResult.isFetched]. */
    IsFetched({ it.isFetched }),

    /** [QueryResult.isFetchedAfterMount]. */
    IsFetchedAfterMount({ it.isFetchedAfterMount }),

    /** [QueryResult.isEnabled]. */
    IsEnabled({ it.isEnabled }),

    /** [QueryResult.isPending]. */
    IsPending({ it.isPending }),

    /** [QueryResult.isSuccess]. */
    IsSuccess({ it.isSuccess }),

    /** [QueryResult.isError]. */
    IsError({ it.isError }),

    /** [QueryResult.isFetching]. */
    IsFetching({ it.isFetching }),

    /** [QueryResult.isPaused]. */
    IsPaused({ it.isPaused }),

    /** [QueryResult.isLoading]. */
    IsLoading({ it.isLoading }),

    /** [QueryResult.isRefetching]. */
    IsRefetching({ it.isRefetching }),
}

/**
 * Which result changes notify an observer (W3-14, TanStack `notifyOnChangeProps`): [All] (the default), a set of
 * properties (`NotifyOnChangeProps(QueryResultProperty.Data)`), or a function returning one, checked on every change
 * (`NotifyOnChangeProps { if (detailed) NotifyOnChangeProps.All else NotifyOnChangeProps(QueryResultProperty.Data) }`).
 * With `throwOnError` set, an `error` change always notifies. The latest result is always in
 * `QueryObserver.getCurrentResult()`; only `QueryObserver.result` (and `watch`) is filtered.
 */
public sealed class NotifyOnChangeProps {
    /** Notify on any change (the default). */
    public data object All : NotifyOnChangeProps()

    /** Notify only when one of [props] changed. */
    public data class Props(
        /** The properties to watch. */
        val props: Set<QueryResultProperty>,
    ) : NotifyOnChangeProps()

    /** Decided by [compute] on every change. */
    public class Computed internal constructor(
        /** Returns the properties to watch now. */
        public val compute: () -> NotifyOnChangeProps,
    ) : NotifyOnChangeProps()

    /** Factories. */
    public companion object {
        /** Notify only when one of [props] changed. */
        public operator fun invoke(vararg props: QueryResultProperty): NotifyOnChangeProps = Props(props.toSet())

        /** Properties computed on every change. */
        public operator fun invoke(compute: () -> NotifyOnChangeProps): NotifyOnChangeProps = Computed(compute)
    }
}

/** [this] with every [NotifyOnChangeProps.Computed] evaluated. */
internal fun NotifyOnChangeProps.resolve(): NotifyOnChangeProps {
    var props = this
    while (props is NotifyOnChangeProps.Computed) props = props.compute()
    return props
}

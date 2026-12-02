package com.typewritermc.realm.authoring

import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.services.libs.telemetry.ServiceTelemetry

/** An operation that reads the realm's graph; each records its graph work under its own [label]. */
enum class GraphOperation(
    internal val label: String,
) {
    /** Installing a view, which marks what its changes reach in the live graph. */
    VIEW_INSTALL("view.install"),

    /** Judging the links and values a commit changed, on a fork of the state it proposes. */
    COMMIT_JUDGE("commit.judge"),

    /** Judging the links and values a previewed edit changes, as a commit would judge them. */
    PREVIEW_JUDGE("preview.judge"),

    /** Replaying the writes an operation stages while it prepares: what a deletion among them reaches. */
    PREPARATION("preparation"),

    /** Judging the links and values a caller's unsaved overlay changes, before an operation reads it. */
    OVERLAY_JUDGE("overlay.judge"),

    /** Binding the names a commit makes resolve. */
    COMMIT_BIND("commit.bind"),

    /** Judging the findings a commit replies with. */
    COMMIT_REPLY("commit.reply"),

    /** A check pass over the live graph. */
    CHECK_PASS("checks.pass"),

    /** Evaluating every check over one captured view, as publication does. */
    CAPTURE_EVALUATION("capture.evaluation"),

    /** Judging the findings a state query replies with. */
    STATE_REPLY("state.reply"),

    /** Judging the findings a release is gated on. */
    RELEASE_JUDGEMENT("release.judgement"),

    /** Reading a view's judged links outside any other operation: an edit's guard, a relation read, a search, a shard. */
    VIEW_READ("view.read"),
}

/** Where the realm records what one operation's graph reads did. */
fun interface GraphWorkRecorder {
    fun record(
        operation: GraphOperation,
        work: GraphWork,
    )

    /** Whether each operation's work lists the keys it recomputed, for a recorder that reads them. */
    val listsKeys: Boolean get() = false
}

/**
 * The realm's graph telemetry. What each operation's graph reads did goes on one counter, split by kind of work, by
 * operation and by kind of query, so an operator sees what every operation cost in graph steps and which queries that
 * work went to.
 */
class RealmGraphTelemetry(
    telemetry: ServiceTelemetry,
) : GraphWorkRecorder {
    private val counter = telemetry.counter("typewriter.realm.graph_work", "{step}")

    override fun record(
        operation: GraphOperation,
        work: GraphWork,
    ) {
        work.countsByKind().forEach { (query, counts) ->
            counter.add(counts.computed, KIND to "computed", OPERATION to operation.label, QUERY to query)
            counter.add(counts.cleaned, KIND to "cleaned", OPERATION to operation.label, QUERY to query)
            counter.add(counts.dirtied, KIND to "dirtied", OPERATION to operation.label, QUERY to query)
            counter.add(counts.walked, KIND to "walked", OPERATION to operation.label, QUERY to query)
            counter.add(counts.read, KIND to "read", OPERATION to operation.label, QUERY to query)
        }
    }

    private companion object {
        const val KIND = "graph.work"
        const val OPERATION = "realm.operation"
        const val QUERY = "query.kind"
    }
}

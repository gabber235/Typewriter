package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.discovery.ReportedKey
import com.typewritermc.discovery.ReportedLimit
import com.typewritermc.discovery.runExtension
import com.typewritermc.formula.NamedValue
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.check.CheckedExpression
import com.typewritermc.formula.check.WrittenValue
import com.typewritermc.formula.check.writtenValues
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.eval.evaluate
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.serversOn
import com.typewritermc.realm.authoring.storedCodec
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.named
import com.typewritermc.types.toSkir
import skirout.editor.v1.checking.ServerAnswer
import skirout.editor.v1.checking.ServerFact
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** How [value] comes to be used: always when there are no [conditions], else while each of them holds. */
private class ServerUse(
    val value: ServerValue,
    val conditions: List<CheckedExpression?> = emptyList(),
)

/** What servers say something about in the value a formula [written] out by name, which can hold several. */
internal class WrittenOnServers(
    val written: WrittenValue,
    val values: List<ServerValue>,
)

/** A value in content that servers say something about: the Kotlin [value] of the code type [type], which sits at [at]. */
internal data class ServerValue(
    val type: TypeDefinitionId,
    val value: Any,
    val at: ValueLocation,
)

/**
 * What a creator reads about the [stored] values of [resource], and about those its formulas give or write out, that a game
 * server lacks, cannot take or never reported. A formula whose value depends on where it runs has no value to ask about
 * here, but what it writes out by name is known. A server on which it never gets to that value does not need it, and where
 * that cannot be told the finding only warns.
 */
context(reads: RealmReads)
internal fun serverFindings(
    resource: ResourceId,
    stored: List<ServerValue>,
): List<ContentFinding> {
    if (extensions.reported.reports.isEmpty()) return emptyList()
    val sites = reads.read(FormulasOf(resource))
    val always = (stored + sites.flatMap { computedValues(it) }).map { ServerUse(it) }
    val written =
        sites.flatMap { site ->
            val checked = reads.read(CheckFormula(site.at))?.takeIf { it.problems.isEmpty() } ?: return@flatMap emptyList()
            writtenOnServers(checked.tree, site.at).flatMap { found -> found.values.map { ServerUse(it, found.written.conditions) } }
        }
    return (always + written)
        .groupBy({ it.value }, { it.conditions })
        .flatMap { (value, ways) -> findingsOn(value, Reached(ways)) }
}

/** The values the formula [tree] at [at] writes out by name that servers say something about, wherever it runs. */
context(reads: RealmReads)
internal fun writtenOnServers(
    tree: CheckedExpression,
    at: ValueLocation,
): List<WrittenOnServers> {
    val environment = SourceEvaluationEnvironment(reads)
    return tree.writtenValues().map { written ->
        val given = with(environment) { written.value.evaluate(emptyMap(), at) } as? Evaluation.Value
        val whole = given?.let { environment.complete(it.value, at) } as? Evaluation.Value
        WrittenOnServers(written, whole?.let { valuesIn(it.value, at, environment) }.orEmpty())
    }
}

/**
 * The values the formula at [site] gives that servers say something about. One it only passes on from a resource it names
 * is left out, since that resource has the finding itself.
 */
context(reads: RealmReads)
private fun computedValues(site: FormulaSite): List<ServerValue> {
    if (site.computedAtFunction || site.changes || site.body) return emptyList()
    val environment = SourceEvaluationEnvironment(reads)
    val given = (evaluationOf(site.holder) as? Evaluation.Value)?.let { environment.complete(it.value, site.at) } as? Evaluation.Value
    val values = given?.let { valuesIn(it.value, site.at, environment) }.orEmpty()
    if (values.isEmpty()) return emptyList()
    val passedOn =
        site.formula.references.mapNotNull { it.target }.distinct().flatMap { target ->
            val named =
                try {
                    environment.complete(environment.exported(target), ValueLocation.of(target.toSkir()))
                } catch (_: FailedEvaluation) {
                    return@flatMap emptyList()
                }
            (named as? Evaluation.Value)?.let { valuesIn(it.value, site.at, environment) }.orEmpty()
        }
    return values - passedOn.toSet()
}

/** Every value inside the evaluated [value] that servers say something about, each as if it sits at [at]. */
context(reads: RealmReads)
private fun valuesIn(
    value: Any?,
    at: ValueLocation,
    environment: SourceEvaluationEnvironment,
): List<ServerValue> {
    val reported = extensions.reported

    fun own(
        type: TypeUse,
        value: Any,
    ): List<ServerValue> {
        val definition = type.named?.definition?.takeIf(reported::concerns) ?: return emptyList()
        val native = runExtension({ environment.binding(type).fromValueAny(value, environment) }) { null }
        return listOfNotNull(native?.let { ServerValue(definition, it, at) })
    }

    fun inside(value: Any?): List<ServerValue> =
        when (value) {
            is RecordValue -> own(value.type, value) + value.fields.values.flatMap(::inside)
            is NamedValue -> own(value.type, value) + inside(value.value)
            is Map<*, *> -> value.entries.flatMap { inside(it.key) + inside(it.value) }
            is Iterable<*> -> value.flatMap(::inside)
            else -> emptyList()
        }
    return inside(value)
}

/** What is wrong with [content] on the servers it is [reached] on: that they lack it, or that it does not fit what they say. */
context(reads: RealmReads)
internal fun findingsOn(
    content: ServerValue,
    reached: Reached,
): List<ContentFinding> {
    val reported = extensions.reported
    return runExtension({
        reported.key(content.type)?.let { it.presence(content, reached) }.orEmpty() +
            reported.limits(content.type).flatMap { it.unfit(content, reached) } +
            reported
                .limits(content.type)
                .map { it.reported }
                .filter { it.isOfServer }
                .distinct()
                .flatMap { it.untold(content, reached) }
    }) { failure ->
        listOf(ContentFinding("server_check_failed", "This value could not be compared with the servers: ${failure.message}", content.at))
    }
}

/**
 * That servers do not have [content], or did not say whether they do. While the realm did not read what they say, such as
 * right after it started, nothing can tell a right value from a wrong one, so that blocks publication until it did.
 */
context(reads: RealmReads)
private fun ReportedKey.presence(
    content: ServerValue,
    reached: Reached,
): List<ContentFinding> {
    val value = "$label `${named(content.value)}`"
    val answers =
        reads.read(serversOn(this, content.value)) ?: return listOf(
            ContentFinding(SERVERS_UNREAD, "Typewriter is still reading whether the servers have the $value.", content.at),
        )
    val without = answers.filter { it.says !is ServerFact.FactsWrapper }.mapNotNull { it.reachedBy(reached) }

    fun finding(
        says: ServerFact,
        code: String,
        severity: DiagnosticSeverity,
        among: List<ReachedServer> = without,
        message: (servers: String) -> String,
    ): ContentFinding? =
        among.map { it.answer }.filter { it.says == says }.takeIf { it.isNotEmpty() }?.let { servers ->
            ContentFinding(code, message(servers.names()), content.at, severity = severity)
        }
    val (needed, perhaps) = without.partition { it.isCertain || open }
    return listOfNotNull(
        finding(ServerFact.MISSING, "server_lacks_value", if (open) DiagnosticSeverity.WARNING else DiagnosticSeverity.ERROR, needed) {
            if (open) "The $value is not known on $it, so something else has to add it." else "The $value does not exist on $it."
        },
        finding(ServerFact.MISSING, "server_lacks_value", DiagnosticSeverity.WARNING, perhaps) {
            "The $value does not exist on $it. $MAYBE_UNUSED"
        },
        finding(ServerFact.UNREPORTED, "server_not_reported", DiagnosticSeverity.WARNING) {
            "Nobody knows yet whether the $value exists on $it: no report came in."
        },
        finding(ServerFact.UNREPORTED_OFFLINE, "server_not_reported", DiagnosticSeverity.WARNING) {
            "Nobody knows whether the $value exists on $it: offline, and no report ever came in."
        },
        finding(ServerFact.CANNOT_TELL, "server_cannot_tell", DiagnosticSeverity.WARNING) {
            "Nobody can check whether the $value exists on $it: a report came in, and it cannot tell."
        },
    )
}

/**
 * That whether [content] fits depends on what servers say of themselves, and some did not. A value of a kind servers list
 * has [presence] to say so, while this one has nothing else. Unread reports block publication here for the same reason.
 */
context(reads: RealmReads)
private fun ReportedKey.untold(
    content: ServerValue,
    reached: Reached,
): List<ContentFinding> {
    val answers =
        reads.read(serversOn(this, null)) ?: return listOf(
            ContentFinding(SERVERS_UNREAD, "Typewriter is still reading what the servers say of themselves.", content.at),
        )

    fun finding(
        says: ServerFact,
        code: String,
        message: (servers: String) -> String,
    ): ContentFinding? =
        answers.filter { it.says == says && it.reachedBy(reached) != null }.takeIf { it.isNotEmpty() }?.let { servers ->
            ContentFinding(code, message(servers.names()), content.at, severity = DiagnosticSeverity.WARNING)
        }
    return listOfNotNull(
        finding(ServerFact.UNREPORTED, "server_not_reported") {
            "Nobody knows yet whether this fits $it: no report about the server itself came in."
        },
        finding(ServerFact.UNREPORTED_OFFLINE, "server_not_reported") {
            "Nobody knows whether this fits $it: offline, and no report about the server itself ever came in."
        },
        finding(ServerFact.CANNOT_TELL, "server_cannot_tell") {
            "Nobody can check whether this fits $it: a report about the server itself came in, and it cannot tell."
        },
    )
}

/** What a server says of a value. It [isCertain] to need it unless only running the formula tells whether it gets there. */
private class ReachedServer(
    val answer: ServerAnswer,
    val isCertain: Boolean,
)

/** This server while the value is [reached] on it, or null when it never is. */
context(reads: RealmReads)
private fun ServerAnswer.reachedBy(reached: Reached): ReachedServer? =
    reached.on(engine).let { used -> if (used == false) null else ReachedServer(this, isCertain = used == true) }

/** The code of a finding that only says the realm did not read its servers yet. */
internal const val SERVERS_UNREAD = "servers_unread"

private const val MAYBE_UNUSED = "Whether this formula uses it there shows only when it runs."

/**
 * That [content] does not fit what servers say about the value it holds or about themselves, one finding for the servers
 * with one problem.
 */
context(reads: RealmReads)
private fun ReportedLimit.unfit(
    content: ServerValue,
    reached: Reached,
): List<ContentFinding> {
    val held = if (reported.isOfServer) null else key(content.value)
    return reads
        .read(serversOn(reported, held))
        .orEmpty()
        .mapNotNull { answer ->
            val facts = (answer.says as? ServerFact.FactsWrapper)?.value ?: return@mapNotNull null
            val problem = problem(content.value, storedCodec.decode(reported.fact, facts)) ?: return@mapNotNull null
            answer.reachedBy(reached)?.let { (problem to it.isCertain) to answer }
        }.groupBy({ it.first }, { it.second })
        .map { (found, servers) ->
            val (problem, isCertain) = found
            ContentFinding(
                "server_value_unfit",
                "On ${servers.names()}: $problem" + if (isCertain) "" else " $MAYBE_UNUSED",
                field?.let { content.at.field(it) } ?: content.at,
                severity = if (blocks && isCertain) DiagnosticSeverity.ERROR else DiagnosticSeverity.WARNING,
            )
        }
}

private fun List<ServerAnswer>.names(): String = joinToString { it.name }

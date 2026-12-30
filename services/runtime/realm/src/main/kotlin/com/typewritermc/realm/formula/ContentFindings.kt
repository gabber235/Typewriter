package com.typewritermc.realm.formula

import com.typewritermc.authoring.edit.isWithin
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.events.DeadlineSubscriberDefinition
import com.typewritermc.events.GoesOnForPlayersDefinition
import com.typewritermc.events.StartsOnServerDefinition
import com.typewritermc.events.StoredVariableDefinition
import com.typewritermc.events.VariableOverrideDefinition
import com.typewritermc.events.VariableSubscriberDefinition
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.constantParts
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.evaluate
import com.typewritermc.formula.graph.UntrackedEnvironment
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.Evaluate
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.asked
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.library.BookUseDefinition
import com.typewritermc.realm.authoring.EngineCoverageOf
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.titleOf
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.realm.authoring.unimportedUses
import com.typewritermc.searches.SavedSearchDefinition
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Instant

/** Where a finding about the realm as a whole sits: the subject of every realm wide check and of realm structure. */
internal val REALM_SUBJECT = ValueLocation.of(ResourceId(value = "typewriter.realm"))

/**
 * One problem a creator sees on a resource's content, at the field it is about. [related] points at other uses. An error
 * blocks publication; a warning tells the creator without blocking it.
 */
data class ContentFinding(
    val code: String,
    val message: String,
    val at: ValueLocation,
    val related: List<ValueLocation> = emptyList(),
    val severity: DiagnosticSeverity = DiagnosticSeverity.ERROR,
)

/**
 * What a creator sees of one resource's content. One reporter per fact: a hook that failed on it, each structure rule
 * it breaks, each way it cannot follow its variable, each value that does not fit its schema or its Kotlin type refuses, each broken link it holds, each book it uses without importing it, each emptied reference once per distinct name at a formula, and
 * each problem the checker found, each formula whose evaluation failed by itself, each that needs a live value it decides, and each that rolls where
 * nothing rolls it again, each formula that would give an owner, and each that repeats a key or element. The checker stays silent on an
 * emptied reference, so it is reported once, here; a value that needed something missing or broken elsewhere is silent,
 * since that source has its own finding.
 */
internal data class ContentFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> =
        buildList {
            val root =
                ValueLocation(
                    resource = resource,
                    path =
                        skirout.editor.v1.type_catalog.ValuePath
                            .partial(),
                )
            hookFailures(resource).forEach { add(ContentFinding("dynamic_failed", it.message, root)) }
            addAll(reads.read(EntryFindings(resource)))
            addAll(reads.read(StructureOf(resource)))
            addAll(reads.read(ConfigurationFindings(resource)))
            addAll(reads.read(FitOf(resource)))
            addAll(reads.read(LinkProblemsOf(resource)))
            addAll(reads.read(LiveSelfReads(resource)))
            val sites = reads.read(FormulasOf(resource))
            addAll(computedOwnership(sites))
            addAll(computedRepeats(sites))
            sites.forEach { site ->
                if (site.computedAtFunction) {
                    add(ContentFinding("formula_computed_function", "A function's body is stored as its value, not computed.", site.at))
                    return@forEach
                }
                site.formula
                    .deletedNames()
                    .distinctBy { it.message }
                    .forEach { add(ContentFinding(it.code, it.message, site.at)) }
                val checked = reads.read(CheckFormula(site.at))
                checked?.problems?.forEach { add(ContentFinding(it.code, it.message, site.at)) }
                val failures = checked?.let { constantFailures(it, site.at) }.orEmpty()
                failures.ifEmpty { listOfNotNull(failureOf(evaluationOf(site.holder))) }.forEach {
                    add(ContentFinding("formula_failed", it, site.at))
                }
                // Something wrong at the same formula says more, such as a requirement that rolls.
                if (none { it.at == site.at }) rolledOnce(site)?.let(::add)
                addAll(everyRowReads(site))
            }
        }
}

/**
 * One finding for each place in [resource] that uses something of a book it does not import. A name in one of its formulas
 * counts at that formula, however often the formula uses the book. The imports to change are related.
 */
context(reads: RealmReads)
private fun importFindings(resource: ResourceId): List<ContentFinding> {
    val uses = unimportedUses(resource).ifEmpty { return emptyList() }
    val sites = reads.read(FormulasOf(resource))
    return uses
        .map { use -> use.copy(at = sites.firstOrNull { use.at.isWithin(it.at) }?.at ?: use.at) }
        .distinct()
        .map { (missing, at) ->
            val book = titleOf(missing.book)?.let { "the book \"$it\"" } ?: "a book without a title"
            ContentFinding(
                code = "book_not_imported",
                message = "This uses something of $book, which is not among the imports here. Import that book to use it.",
                at = at,
                related = listOf(ValueLocation.of(missing.importer).field("imports")),
            )
        }
}

/**
 * What only some kinds of entry can have wrong: the warning that no engine runs the type of [resource], what it uses of
 * books it does not import, what is wrong with its requirements, its keys and what it holds, with how it follows, waits
 * for or overrides a variable, with what a saved search lost, with the server its links run on, with the list it goes on
 * for, and with its inputs and those its links fill in. The graph keeps a result and its reads for every resource, so each
 * kind is asked here, once it applies, and costs every other resource no result of its own.
 */
internal data class EntryFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val authored = tracked()
        val type = authored.configuredType(resource) ?: return emptyList()
        return buildList {
            noEngineRuns(type)?.let(::add)
            addAll(importFindings(resource))
            addAll(borderFindings(resource))
            if (authored.typeCatalog.isNominalSubtype(type, BookUseDefinition.id)) addAll(reads.read(UseFindings(resource)))
            if (valuesOf(reads).requirements(resource) != null) addAll(reads.read(RequirementFindings(resource)))
            if (authored.typeCatalog.isNominalSubtype(type, StoredVariableDefinition.id)) {
                addAll(reads.read(KeyFindings(resource)))
                addAll(reads.read(HoldsFindings(resource)))
            }
            if (authored.typeCatalog.isNominalSubtype(type, VariableSubscriberDefinition.id)) {
                addAll(reads.read(VariableEventFindings(resource)))
            }
            if (authored.typeCatalog.isNominalSubtype(type, DeadlineSubscriberDefinition.id)) {
                addAll(reads.read(DeadlineEventFindings(resource)))
            }
            if (authored.typeCatalog.isNominalSubtype(type, SavedSearchDefinition.id)) {
                addAll(reads.read(SavedSearchFindings(resource)))
            }
            if (authored.typeCatalog.isNominalSubtype(type, VariableOverrideDefinition.id)) {
                addAll(reads.read(OverrideFindings(resource)))
            }
            if (authored.typeCatalog.isNominalSubtype(type, StartsOnServerDefinition.id)) {
                addAll(reads.read(EventServerFindings(resource)))
            }
            if (authored.typeCatalog.isNominalSubtype(type, GoesOnForPlayersDefinition.id)) {
                addAll(reads.read(OfflineListFindings(resource)))
            }
            if (isChained(type)) addAll(reads.read(InputFindings(resource)))
        }
    }

    /**
     * The warning that no engine of the realm runs [type], naming what the source parts that handle it need, or null
     * when an engine runs it or nothing is known. It reads only the coverage of [type], so a coverage change reruns the
     * resources of the types it changed and no other.
     */
    @OptIn(UntrackedEnvironment::class)
    context(reads: RealmReads)
    private fun noEngineRuns(type: TypeDefinitionId): ContentFinding? {
        val needs = reads.read(EngineCoverageOf(type)).takeIf { it.isNotEmpty() } ?: return null
        // Display names come with the catalog, and only a new generation changes the catalog, which resets the graph.
        val name =
            reads.environment.view.catalog.displays
                .publishedType(type)
                ?.display
                ?.name ?: "this entry"
        return ContentFinding(
            code = "no_engine_runs",
            message = "No engine runs $name: it ${needs.joinToString("; ")}.",
            at = ValueLocation.of(resource),
            severity = DiagnosticSeverity.WARNING,
        )
    }
}

/**
 * What the formula at [holder] gives while it is written. One that reads the clock has no moment to answer for, and one
 * that rolls anew each time no event or chain, so whether it fails is unknown; values that read each other do so at any
 * moment and for any roll, so a sample of both finds them.
 */
context(reads: RealmReads)
internal fun evaluationOf(holder: ValueLocation): Evaluation<Any?> {
    val written = reads.read(Evaluate(holder)).unlessKept(holder)
    if (!written.waits) return written
    val sampled = asked({ SAMPLE_MOMENT }, FormulaRun.Once) { now, run -> Evaluate(holder, now = now, run = run) }
    return if ((sampled as? Evaluation.Failed)?.reason is FormulaFailure.Cycle) sampled else written
}

private val Evaluation<Any?>.waits: Boolean
    get() = (this as? Evaluation.Failed)?.reason.let { it == FormulaFailure.NoTime || it == FormulaFailure.NoRun }

/** This answer, or for a formula at [holder] that is asked once and kept, the one with the roll it keeps. */
context(reads: RealmReads)
private fun Evaluation<Any?>.unlessKept(holder: ValueLocation): Evaluation<Any?> {
    if ((this as? Evaluation.Failed)?.reason != FormulaFailure.NoRun) return this
    val site = reads.read(FormulasOf(holder.resource)).firstOrNull { it.holder == holder } ?: return this
    return if (rollsAgain(site)) this else asked(null, FormulaRun.Once) { _, run -> Evaluate(holder, run = run) }
}

/**
 * What the parts of [formula] that read nothing fail with, such as a day that does not exist. They fail wherever and
 * whenever the formula runs, so a creator hears of them where the whole one cannot run yet: in changes, in a function's
 * body, and where it reads the clock or a player.
 */
context(reads: RealmReads)
internal fun constantFailures(
    formula: CheckedFormula,
    at: ValueLocation,
): List<String> {
    if (formula.problems.isNotEmpty()) return emptyList()
    val environment = SourceEvaluationEnvironment(reads)
    return formula.tree
        .constantParts()
        .mapNotNull { part -> failureOf(with(environment) { part.evaluate(emptyMap(), at) }) }
        .distinct()
}

private val SAMPLE_MOMENT = Instant.fromEpochSeconds(0)

/** What a creator reads about a failed evaluation, or null when it did not fail by itself. */
internal fun failureOf(evaluation: Evaluation<Any?>): String? =
    when (val reason = (evaluation as? Evaluation.Failed)?.reason) {
        null, is FormulaFailure.Unfilled, is FormulaFailure.Dependency, is FormulaFailure.NoValue -> null
        FormulaFailure.NoTime, FormulaFailure.NoRun -> null
        is FormulaFailure.Duplicate, is FormulaFailure.NotTakenAlong -> null
        is FormulaFailure.Dropped -> "$reason."
        is FormulaFailure.ProviderThrew -> "This formula failed: ${reason.message}"
        FormulaFailure.Overflow -> "This formula failed: a number got too large."
        FormulaFailure.DivisionByZero -> "This formula failed: it divides by zero."
        FormulaFailure.NotFinite -> "This formula failed: a number is not finite."
        FormulaFailure.RecursionLimit -> "This formula failed: its functions call each other too deeply."
        FormulaFailure.StepLimit -> "This formula failed: it takes too many steps."
        is FormulaFailure.Cycle -> "These values read each other: ${reason.through.joinToString { it.value }}."
    }

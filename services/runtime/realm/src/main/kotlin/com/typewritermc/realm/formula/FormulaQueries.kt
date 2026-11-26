@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.formula

import com.typewritermc.authoring.AuthoredReads
import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.BoundPath
import com.typewritermc.authoring.FieldPath
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.append
import com.typewritermc.authoring.boundCollectionPath
import com.typewritermc.authoring.boundPath
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.text
import com.typewritermc.checking.InputIdentity
import com.typewritermc.discovery.DynamicHook
import com.typewritermc.discovery.runExtension
import com.typewritermc.formula.DynamicBuilder
import com.typewritermc.formula.ExportBuilder
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.ItemScopeBuilder
import com.typewritermc.formula.ScopeBuilder
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.check.CheckedBinding
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.check
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.eval.FunctionValue
import com.typewritermc.formula.eval.evaluate
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.realm.authoring.CapturedAuthoringReads
import com.typewritermc.realm.authoring.EvidenceEntry
import com.typewritermc.realm.authoring.Fact
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.ownLinksAt
import com.typewritermc.realm.authoring.ownershipRelations
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.field
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.RuleOrigin
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** Which level of one resource's names a hook speaks to: one own field's scope, or the scope of its contents. */
sealed interface ScopeTarget {
    /** The scope of the resource's contents, which every resource it owns looks names up in. */
    data object Contents : ScopeTarget

    /** The scope of the own field [name], which only formulas below that field look names up in. */
    data class Field(
        val name: String,
    ) : ScopeTarget
}

/** What hooks said on one level: names, each with the resources it means, and the owners whose contents it includes. */
data class LevelSaid(
    val names: Map<String, Set<ResourceId>>,
    val includes: Set<ResourceId>,
)

/**
 * An `each` a hook declared over a list of its own resource: the [ordinal]th `each` of the [hook]th hook, for [target].
 * Each item of [list] runs its block apart, as a row of [ScopeSaid].
 */
data class EachDeclaration(
    val hook: Int,
    val ordinal: Int,
    val target: ScopeTarget,
    val list: ValueLocation,
)

/** A hook that failed by itself on one resource. */
data class HookFailure(
    val origin: RuleOrigin,
    val message: String,
)

/**
 * What every hook said about one resource outside the items of its own lists: the names and includes of each level,
 * the lists whose items speak for themselves, its export and its failures.
 */
data class DynamicOutput(
    val levels: Map<ScopeTarget, LevelSaid>,
    val eaches: List<EachDeclaration>,
    val exports: ValueLocation?,
    val failures: List<HookFailure>,
)

/**
 * What the hooks say about [resource]. A hook that fails by itself, through its own exception, a LinkageError or a
 * stack overflow, adds a failure and nothing else, so a broken extension costs one finding and the other hooks keep
 * working. Only cancellation, graph control and fatal JVM errors pass through. The items of an `each` over a list of
 * [resource] are not run here: each is a row of [ScopeSaid], so adding, removing or renaming one runs no hook again.
 */
internal data class DynamicOf(
    val resource: ResourceId,
) : RealmQuery<DynamicOutput> {
    context(reads: RealmReads)
    override fun compute(): DynamicOutput {
        val authored = tracked()
        val output = DynamicOutputBuilder()
        extensions.hooks.forEachIndexed { index, hook -> output.run(index, hook, authored, resource, item = null) }
        return output.build()
    }
}

/** The one item of one `each` a hook runs for: the item [item] of its [ordinal]th `each`. */
internal data class ItemPick(
    val ordinal: Int,
    val item: ItemId,
)

/** Collects what hooks said about one resource, each hook kept apart until it finishes. */
internal class DynamicOutputBuilder {
    private val levels = linkedMapOf<ScopeTarget, LevelBuilder>()
    private val eaches = mutableListOf<EachDeclaration>()
    private var exports: ValueLocation? = null
    private val failures = mutableListOf<HookFailure>()

    /** Runs the [index]th [hook] on [resource]; with [item], only that item's block says anything. */
    fun run(
        index: Int,
        hook: DynamicHook,
        authored: CapturedAuthoringReads,
        resource: ResourceId,
        item: ItemPick?,
    ) {
        val binding = authored.bindResource(ValueLocation.of(resource), hook.match) ?: return
        val said = HookRun(authored, resource, index, item)
        runExtension({
            hook.run(said, binding)
            said.levels.forEach { (target, level) -> levels.getOrPut(target) { LevelBuilder() }.addAll(level) }
            eaches += said.eaches
            said.exports?.let { exports = it }
        }) { failure -> failures += HookFailure(hook.origin, failure.message ?: failure::class.simpleName.orEmpty()) }
    }

    fun build(): DynamicOutput = DynamicOutput(levels.mapValues { it.value.build() }, eaches, exports, failures)
}

/**
 * What one run of hook [hook] said, kept apart until it finishes, so a hook that fails adds nothing. Without [item] it
 * says what the hook says outside the items of its own lists. With [item] it says only what that item's block says.
 */
private class HookRun(
    private val reads: AuthoredReads,
    private val resource: ResourceId,
    private val hook: Int,
    private val item: ItemPick?,
) : DynamicBuilder,
    AuthoredReads by reads {
    val levels = linkedMapOf<ScopeTarget, LevelBuilder>()
    val eaches = mutableListOf<EachDeclaration>()
    var exports: ValueLocation? = null
    private var ordinal = 0

    override fun scope(
        field: FieldPath,
        block: ScopeBuilder.() -> Unit,
    ) {
        val name = field.path.rootField() ?: return
        Level(ScopeTarget.Field(name)).block()
    }

    override fun scopeContents(block: ScopeBuilder.() -> Unit) = Level(ScopeTarget.Contents).block()

    override fun exports(block: ExportBuilder.() -> Unit) {
        if (item != null) return
        val output = this
        object : ExportBuilder {
            override fun value(field: FieldPath) {
                output.exports = ValueLocation.of(output.resource).append(field.path)
            }
        }.block()
    }

    private fun levelOf(target: ScopeTarget) = levels.getOrPut(target) { LevelBuilder() }

    private inner class Level(
        private val target: ScopeTarget,
    ) : ScopeBuilder,
        AuthoredReads by reads {
        private val run = this@HookRun

        override fun resource(
            name: String,
            id: ResourceId,
        ) {
            if (run.item == null) run.levelOf(target).add(name, id)
        }

        override fun include(owner: ResourceId) {
            if (run.item == null) run.levelOf(target).include(owner)
        }

        override fun <T> each(
            list: BoundPath<List<T>>,
            block: ItemScopeBuilder.(T) -> Unit,
        ) {
            val at = run.ordinal++
            val itemType = list.itemType()
            val picked = run.item
            when {
                picked != null -> if (at == picked.ordinal) runItem(list.location, itemType, picked.item, block)
                list.location.resource == run.resource -> run.eaches += EachDeclaration(run.hook, at, target, list.location)
                else -> run.reads.members(boundCollectionPath(list.location)).forEach { runItem(list.location, itemType, it, block) }
            }
        }

        private fun <T> runItem(
            list: ValueLocation,
            itemType: TypeUse,
            id: ItemId,
            block: ItemScopeBuilder.(T) -> Unit,
        ) {
            val value = run.reads.read(boundPath<T>(list.item(id), itemType)) as? Availability.Available ?: return
            run.Item(target).block(value.value)
        }
    }

    private inner class Item(
        private val target: ScopeTarget,
    ) : ItemScopeBuilder,
        AuthoredReads by reads {
        private val run = this@HookRun

        override fun resource(
            name: String,
            id: ResourceId,
        ) = run.levelOf(target).add(name, id)

        override fun include(owner: ResourceId) = run.levelOf(target).include(owner)
    }
}

/** The type of each item of a list this path holds; a hook that runs `each` over anything else fails. */
private fun BoundPath<*>.itemType(): TypeUse =
    (expected as? TypeUse.NamedWrapper)
        ?.value
        ?.takeIf { it.definition == StandardTypes.list }
        ?.arguments
        ?.singleOrNull()
        ?: throw IllegalArgumentException("each runs over a list, but ${location.path.text} holds another type.")

private class LevelBuilder {
    private val names = linkedMapOf<String, LinkedHashSet<ResourceId>>()
    private val includes = linkedSetOf<ResourceId>()

    fun add(
        name: String,
        id: ResourceId,
    ) {
        names.getOrPut(name) { linkedSetOf() } += id
    }

    fun include(owner: ResourceId) {
        includes += owner
    }

    fun addAll(other: LevelBuilder) {
        other.names.forEach { (name, ids) -> ids.forEach { add(name, it) } }
        includes += other.includes
    }

    fun build(): LevelSaid = LevelSaid(names.mapValues { it.value.toSet() }, includes.toSet())
}

/** The name of the first field of this path: the own field a formula below it belongs to. */
internal fun skirout.editor.v1.type_catalog.ValuePath.rootField(): String? =
    (segments.firstOrNull() as? PathSegment.FieldWrapper)?.value?.name

/** The formulas [resource] stores, read from its whole record along its current schema. */
internal data class FormulasOf(
    val resource: ResourceId,
) : RealmQuery<List<FormulaSite>> {
    context(reads: RealmReads)
    override fun compute(): List<FormulaSite> {
        val authored = tracked()
        val record = authored.record(resource) ?: return emptyList()
        return record.formulaSites(resource, authored.viewCatalog.checked)
    }
}

/**
 * Whether [resource] gets a content subject: it stores a formula, a hook failed on it, its owner chain loops, or it
 * does not fit its schema. Its own query, so discovery reruns per resource and stops on an equal answer.
 */
internal data class HoldsContent(
    val resource: ResourceId,
) : RealmQuery<Boolean> {
    context(reads: RealmReads)
    override fun compute(): Boolean =
        reads.read(FormulasOf(resource)).isNotEmpty() ||
            reads.read(FitOf(resource)).isNotEmpty() ||
            reads.read(HookFailures.row(resource)) != null ||
            reads.read(OwnerChain(resource)).loops
}

/**
 * The resource that owns [resource]: the target of its own link at the owned end of an ownership relation. It reads
 * only the links stored at those ends and that one stored value, so a change elsewhere in the record, such as a link
 * added to a page's elements, or in the owner never reruns it.
 */
internal data class OwnerOf(
    val resource: ResourceId,
) : RealmQuery<ResourceId?> {
    context(reads: RealmReads)
    override fun compute(): ResourceId? {
        val owned = ownershipRelations.mapTo(linkedSetOf()) { it.second.id }
        val link = owned.firstNotNullOfOrNull { ownLinksAt(resource, it).firstOrNull() } ?: return null
        reads.read(Fact(InputIdentity.Value(link.id.location)))
        return link.target.resource
    }
}

/** The owners above a resource, nearest first, and whether the chain returns to a resource it passed. */
data class Owners(
    val chain: List<ResourceId>,
    val loops: Boolean,
)

/**
 * The one climb that scopes and the loop finding share. It reads owners only, so a name changed in some scope never
 * reruns it, and it remembers where it has been, so a hand made ownership loop ends.
 */
internal data class OwnerChain(
    val resource: ResourceId,
) : RealmQuery<Owners> {
    context(reads: RealmReads)
    override fun compute(): Owners {
        val seen = linkedSetOf(resource)
        var owner = reads.read(OwnerOf(resource))
        while (owner != null && seen.add(owner)) owner = reads.read(OwnerOf(owner))
        return Owners(chain = seen.drop(1), loops = owner != null)
    }
}

/**
 * What [name] means at a formula: the resources at the nearest level that has it, that level's own names and the names
 * of every level it includes together. The firewall between a scope and a formula: a changed scope reruns this, and
 * only a changed answer reruns the formula. It reads one row of each index per level it visits, so a name changed
 * elsewhere in a level never reruns it.
 */
internal data class NameAt(
    val at: ValueLocation,
    val name: String,
) : RealmQuery<List<ResourceId>>,
    EvidenceEntry {
    context(reads: RealmReads)
    override fun compute(): List<ResourceId> =
        levelsAt(at)
            .firstNotNullOfOrNull { level ->
                withIncludes(level)
                    .flatMapTo(
                        sortedSetOf(compareBy { it.value }),
                    ) {
                        reads
                            .read(ScopeNames.row(it.named(name)))
                            .orEmpty()
                            .values
                            .flatten()
                    }.takeIf { it.isNotEmpty() }
                    ?.toList()
            }.orEmpty()

    /** One entry for the whole scope: a check that looked [name] up depends on its answer, not on every name beside it. */
    context(reads: RealmReads)
    override fun entry(): CheckEvidence = CheckEvidence.createScope(at = at, name = name, expected = reads.read(this))
}

/** The checked formula at [at], or null when no formula is stored there or it is not checked. */
internal data class CheckFormula(
    val at: ValueLocation,
) : RealmQuery<CheckedFormula?> {
    context(reads: RealmReads)
    override fun compute(): CheckedFormula? {
        val site = reads.read(FormulasOf(at.resource)).firstOrNull { it.at == at } ?: return null
        if (site.computedAtFunction) return null
        return with(RealmFormulaEnvironment(at, reads)) { site.formula.check(site.expected) }
    }
}

/**
 * The value at [at]: a plain value as stored, a computed one by running its formula, and a function's body as a
 * function value without running it, whose reads land on whoever calls it. The one boundary: every evaluation failure
 * becomes [Evaluation.Failed], so it is memoized and never escapes to a reader. A formula with problems, or one that
 * needs a context the realm cannot fill, is not evaluated.
 */
internal data class Evaluate(
    val at: ValueLocation,
) : RealmQuery<Evaluation<Any?>> {
    context(reads: RealmReads)
    override fun compute(): Evaluation<Any?> =
        try {
            evaluate()
        } catch (failed: FailedEvaluation) {
            Evaluation.Failed(at, failed.reason)
        }

    context(reads: RealmReads)
    private fun evaluate(): Evaluation<Any?> {
        val site = reads.read(FormulasOf(at.resource)).firstOrNull { it.holder == at } ?: return Evaluation.Value(stored())
        if (site.computedAtFunction) return Evaluation.NotEvaluated
        val checked = reads.read(CheckFormula(site.at)) ?: return Evaluation.NotEvaluated
        if (checked.problems.isNotEmpty() || site.expected.context.isNotEmpty() || !checked.reads.isPure) return Evaluation.NotEvaluated
        if (site.body) {
            val parameters = site.expected.parameters.map { CheckedBinding.Named(it.name, it.type) }
            return Evaluation.Value(FunctionValue(checked.tree, parameters, emptyMap(), at))
        }
        return with(RealmEvaluationEnvironment(reads)) { checked.tree.evaluate(emptyMap(), at) }
    }

    /** The plain value stored at [at], through the walk. A plain Var gives its value, which keeps T in its value field. */
    context(reads: RealmReads)
    private fun stored(): Any? {
        val authored = tracked()
        val catalog = authored.viewCatalog.checked
        val record = authored.record(at.resource) ?: throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
        val (type, value) = record.storedAt(at.resource, at.path, catalog) ?: throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
        if (value == DataValue.UNFILLED) throw FailedEvaluation(FormulaFailure.Unfilled(at))
        val plain = (value as? DataValue.NamedWrapper)?.value?.takeIf { it.actualType.definition == VarValueDefinition.id }
        if (plain == null) {
            if (type.isVar()) throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
            return value.toFormulaValue(type, at, catalog)
        }
        val held = plain.actualType.arguments.first()
        val inner = (plain.payload as? DataValue.RecordWrapper)?.field("value") ?: DataValue.UNFILLED
        return inner.toFormulaValue(held, at.field("value"), catalog)
    }

    /** Sorted, so the value is equal whichever member a pass entered first, and readers keep early cutoff. */
    override fun onCycle(members: List<GraphKey<*>>): Evaluation<Any?> =
        Evaluation.Failed(
            at,
            FormulaFailure.Cycle(
                members
                    .filterIsInstance<Evaluate>()
                    .map { it.at.resource }
                    .distinct()
                    .sortedBy { it.value },
            ),
        )
}

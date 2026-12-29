package com.typewritermc.realm.formula

import com.typewritermc.authoring.ValueReplacement
import com.typewritermc.authoring.payload
import com.typewritermc.authoring.writeField
import com.typewritermc.discovery.LiteralName
import com.typewritermc.discovery.LiteralNames
import com.typewritermc.discovery.WrittenLiteral
import com.typewritermc.discovery.runExtension
import com.typewritermc.formula.NamedValue
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.chain.ownField
import com.typewritermc.formula.check.FormulaCompletion
import com.typewritermc.formula.check.FormulaNames
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.caretPoint
import com.typewritermc.formula.check.heldTypes
import com.typewritermc.formula.check.statedOver
import com.typewritermc.formula.graph.IndexTable
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.SourceFormulaEnvironment
import com.typewritermc.formula.values.completions
import com.typewritermc.formula.values.formulaSites
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.realm.authoring.RealmEnvironment
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.formulaTypeNames
import com.typewritermc.realm.authoring.reportingServers
import com.typewritermc.types.FORMULA_USE
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.contentField
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.named
import com.typewritermc.types.record
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import com.typewritermc.types.ResourceId as AuthorResourceId

/**
 * What a creator can write at [caret], counted in UTF-16 units, of [source], the text they have at this formula, which
 * [saved] holds until they save. Its names mean what they would once saved. Null when no formula can be here, and nothing
 * for one that is never checked.
 */
context(reads: RealmReads)
internal fun ValueLocation.completions(
    source: String,
    caret: Int,
    saved: StoredFormula? = null,
): List<FormulaCompletion>? {
    val site = siteHere() ?: return null
    if (site.computedAtFunction) return emptyList()
    val point = caretPoint(source, caret) ?: return emptyList()
    val typed = site.boundAs(point.source, saved?.let { site.keptOf(it, point.source) })
    return site.completions(this, typed, point, RealmFormulaNames(this, reads))
}

/**
 * The types resources hold that can be chosen here, each so that it stays the type its resource holds. The type a definition
 * holds is not offered to that definition itself.
 */
context(reads: RealmReads)
internal fun ValueLocation.offeredTypes(): List<TypeUse> {
    val environment = SourceFormulaEnvironment(this, reads)
    val names: FormulaNames = RealmFormulaNames(this, reads)
    return context(environment, names) { heldTypes() }
        .mapNotNull { (_, holder, thing) -> thing ?: holder.toSkir().takeIf { it != resource }?.let { typeHeldBy(it) } }
        .filter { environment.resolve(it) is Resolution.Ready }
}

/** The type that means whatever [resource] holds as its value. */
context(reads: RealmReads)
private fun typeHeldBy(resource: ResourceId): TypeUse? =
    valuesOf(reads)
        .export(resource)
        ?.path
        ?.ownField
        ?.let { TypeDefinitionId.contentField(resource, it).use() }

/**
 * What the names of [source], which a creator has not saved yet, keep of [saved]: those the draft here states they left
 * alone, else those of the text they saw.
 */
context(reads: RealmReads)
internal fun FormulaSite.keptOf(
    saved: StoredFormula,
    source: String,
): KeptNames? = keptNames(source, formula.statedOver(saved)?.let { listOf(it.asStored()) } ?: listOf(saved.displayed(at), saved.asStored()))

/** The formula here, or the empty one that can start here; null where no formula can be. */
context(reads: RealmReads)
internal fun ValueLocation.siteHere(): FormulaSite? = reads.read(FormulasOf(resource)).firstOrNull { it.at == this } ?: unwritten()

/** The empty formula that can start here, where no text is stored yet; null where no formula can be. */
context(reads: RealmReads)
private fun ValueLocation.unwritten(): FormulaSite? {
    val values = valuesOf(reads)
    val record = values.record(resource) ?: return null
    val empty = DataValue.named(FORMULA_USE, DataValue.record("source" to DataValue.StringValueWrapper("")))
    val started = DataValue.RecordWrapper(record.payload).writeField(path, empty) as? ValueReplacement.Replaced
    val fields = (started?.value as? DataValue.RecordWrapper)?.value?.fields ?: return null
    return record.copy(fields = fields).formulaSites(resource, values.catalog).firstOrNull { it.at == this }
}

/** The names a formula at [at] can choose from, as its scope, the catalog and the providers have them. */
private class RealmFormulaNames(
    private val at: ValueLocation,
    private val reads: RealmReads,
) : FormulaNames {
    override fun scopeNames(): Set<String> =
        with(reads) {
            levelsAt(at)
                .flatMap { withIncludes(it) }
                .flatMapTo(linkedSetOf()) { level ->
                    reads
                        .read(NamesOnLevels.row(level))
                        .orEmpty()
                        .values
                        .flatten()
                }
        }

    override fun functionNames(): Set<String> = with(reads) { extensions.functions.keys }

    override fun typeNames(): Set<String> = with(reads) { formulaTypeNames.keys }

    override fun nameOf(resource: AuthorResourceId): String? = with(reads) { at.nameOf(resource.toSkir()) }

    override val literals: LiteralNames get() = with(reads) { extensions.literals }

    override fun literalValues(literal: LiteralName): List<String> =
        with(reads) {
            val reported = extensions.reported.key(literal.type) ?: return saidOfServers(literal)
            val listed = reportingServers(reported).orEmpty().flatMapTo(linkedSetOf()) { it.facts?.keys.orEmpty() }
            listed.mapNotNull { value -> runExtension({ reported.named(value) }) { null } }
        }
}

/**
 * How to write out every value of [literal] some server says of itself, such as the release it runs. Nothing names one of
 * these but its own text, so only one that text reads back as is offered.
 */
context(reads: RealmReads)
private fun saidOfServers(literal: LiteralName): List<String> {
    val about = extensions.reported
    return about.reports
        .mapNotNull(about::asked)
        .filter { it.isOfServer }
        .flatMap { reported -> reportingServers(reported).orEmpty().flatMap { it.facts?.values.orEmpty() }.map { reported.fact to it } }
        .flatMap { (type, fact) -> runExtension({ heldIn(fact, type, literal.type) }) { emptyList() } }
        .distinct()
        .mapNotNull { value ->
            runExtension({ value.toString() }) { null }?.takeIf { literal.read(it) == WrittenLiteral.Value(value) }
        }
}

/** The Kotlin values of [wanted] that the fields of [fact], one of [type], hold. */
context(reads: RealmReads)
private fun heldIn(
    fact: Any,
    type: TypeDefinitionId,
    wanted: TypeDefinitionId,
): List<Any> {
    val environment = SourceEvaluationEnvironment(reads)
    val said = environment.binding(type.use()).toValueAny(fact, environment) as? RecordValue ?: return emptyList()
    return said.fields.values.mapNotNull { value ->
        val use = (value as? RecordValue)?.type ?: (value as? NamedValue)?.type
        use?.takeIf { it.named?.definition == wanted }?.let { environment.binding(it).fromValueAny(value, environment) }
    }
}

/** The names each level holds directly. Only completion reads whole levels; a check reads [ScopeNames] by name. */
private data object NamesOnLevels : IndexTable<RealmEnvironment, ValueLocation, Said, LevelKey, Set<String>> {
    override val source = ScopeSaid

    context(reads: RealmReads)
    override fun entries(
        key: ValueLocation,
        row: Said,
    ): Map<LevelKey, Set<String>> =
        row.levels
            .filterValues { it.names.isNotEmpty() }
            .entries
            .associate { (target, level) -> LevelKey(key.resource, target) to level.names.keys }
}

package com.typewritermc.formula.chain

import com.typewritermc.discovery.ChainDeclarations
import com.typewritermc.discovery.KeepDeclaration
import com.typewritermc.discovery.LinkDeclaration
import com.typewritermc.formula.check.FormulaOutput
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.droppedOutputs
import com.typewritermc.formula.check.keptNames
import com.typewritermc.formula.values.storedFormula
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.field
import com.typewritermc.types.named
import com.typewritermc.types.toUse
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldValue
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse

/**
 * What a chain passes: a resource of [definition], with its whole [type] once every type argument is known, and the
 * [inputs] every link into it fills in. Its changes [left] something for its links. A chain can begin here when its type
 * says so, and also where one crosses the border of a reusable book and brings nothing but the inputs, which [isBorder] says.
 */
data class ChainStop(
    val definition: TypeDefinitionId,
    val type: CheckedType?,
    val inputs: Set<DeclaredOutput> = emptySet(),
    val left: LeftByChanges = LeftByChanges.NOTHING,
    val isBorder: Boolean = false,
)

/**
 * What the changes of an entry make of what goes along its links. They keep a value by each of the names in [kept], and they
 * [dropped] an output on every way through them where that is true, and on some otherwise.
 */
data class LeftByChanges(
    val kept: Set<String>,
    val dropped: Map<OutputName, Boolean>,
) {
    companion object {
        val NOTHING = LeftByChanges(emptySet(), emptyMap())
    }
}

/**
 * What [declarations] mean for the resources of [catalog]. The realm asks it about a draft and an engine about a
 * publication, so both find the same outputs at the same entry.
 */
class DeclaredChains(
    private val declarations: ChainDeclarations,
    private val catalog: CheckedCatalog,
) {
    /** Whether a resource of [definition] can begin a chain. */
    fun begins(definition: TypeDefinitionId): Boolean =
        declarations.beginnings.any { it == definition || catalog.isNominalSubtype(definition, it) }

    /** What the links in [field] of a resource of [type] supply, by what that type and every type above it declare. */
    fun outputs(
        type: CheckedType,
        field: String,
    ): Set<DeclaredOutput> = outputs(type) { it == field }

    /** What the links of a resource of [type] supply, whichever of its [fields] they are in. */
    fun outputs(
        type: CheckedType,
        fields: (String) -> Boolean = { true },
    ): Set<DeclaredOutput> {
        val applications = (listOfNotNull(type.use.named) + type.schema.ancestors).distinct()
        val links =
            applications.flatMap { applied ->
                declarations.links.filter { it.definition == applied.definition && fields(it.field) }.map { applied to it }
            }
        return links.groupBy { (_, link) -> link.field }.values.flatMapTo(linkedSetOf(), ::outputsOf)
    }

    /** What the [links] of one field supply. An output with a name of its own goes before a field that is called the same. */
    private fun outputsOf(links: List<Pair<NamedTypeUse, LinkDeclaration>>): List<DeclaredOutput> {
        val named = links.flatMap { (applied, link) -> link.outputs.map { DeclaredOutput(it.name, it.type.appliedIn(applied)) } }
        val names = named.mapTo(hashSetOf()) { it.name }
        val fields = links.flatMap { (applied, link) -> link.records.flatMap { fieldsOf(it.appliedIn(applied)) } }
        return named + fields.filter { it.name !in names }
    }

    private fun fieldsOf(record: TypeUse): List<DeclaredOutput> {
        val schema = (catalog.resolve(record) as? Resolution.Ready)?.value?.schema ?: return emptyList()
        return schema.fields.map { DeclaredOutput(it.key, it.type) }
    }

    /** What a link in [field] of a resource of [type] supplies, whose changes [left] this. */
    private fun supplied(
        type: CheckedType,
        field: String,
        left: LeftByChanges,
    ): Set<DeclaredOutput> {
        val outputs = outputs(type, field)
        val names = outputs.mapTo(hashSetOf()) { it.name }
        return outputs + along(type.use.named?.definition, field, left).kept.filter { it !in names }.map(DeclaredOutput::kept)
    }

    /** What of that which changes [left] a link in [field] takes along, which is nothing for one that is followed without them. */
    private fun along(
        definition: TypeDefinitionId?,
        field: String,
        left: LeftByChanges,
    ): LeftByChanges = if (definition != null && keepsOf(definition).any { it.except != field }) left else LeftByChanges.NOTHING

    private fun keepsOf(definition: TypeDefinitionId): List<KeepDeclaration> =
        declarations.keep.filter { it.definition == definition || catalog.isNominalSubtype(definition, it.definition) }

    /** What the changes among the [fields] of [entry], which is of [definition], leave for the entries after it. */
    fun left(
        entry: ResourceIdentity<*>,
        definition: TypeDefinitionId,
        fields: Collection<FieldValue>,
    ): LeftByChanges {
        val field = keepingField(definition) ?: return LeftByChanges.NOTHING
        val changes = fields.firstOrNull { it.name == field }?.value?.changes() ?: return LeftByChanges.NOTHING
        return LeftByChanges(keptNames(changes.source), changes.droppedOutputs(entry.resource))
    }

    /** The field of a resource of [definition] with the changes that leave something for the entries after it. */
    fun keepingField(definition: TypeDefinitionId): String? = keepsOf(definition).map { it.changes }.distinct().singleOrNull()

    /** The fields of a resource of [definition] that list what every link into it fills in. */
    fun inputFields(definition: TypeDefinitionId): List<String> =
        declarations.inputs
            .filter { it.definition == definition || catalog.isNominalSubtype(definition, it.definition) }
            .map { it.field }

    /** What every link into a resource of [definition] with these [fields] fills in. */
    fun inputs(
        definition: TypeDefinitionId,
        fields: Collection<FieldValue>,
    ): Set<DeclaredOutput> =
        inputFields(definition).flatMapTo(needed(definition)) { field -> fields.firstOrNull { it.name == field }?.value.askedInputs() }

    /** The inputs every resource of [definition] has, whatever its creator asks for. */
    fun needed(definition: TypeDefinitionId): MutableSet<DeclaredOutput> =
        declarations.needs
            .filter { it.definition == definition || catalog.isNominalSubtype(definition, it.definition) }
            .mapTo(linkedSetOf()) { DeclaredOutput(it.name, it.type, input = it.name) }

    /**
     * The name of every output some link of a resource of [definition] declares, whether or not a chain follows it. Those its
     * content decides are only known with its whole [type].
     */
    fun names(
        definition: TypeDefinitionId,
        type: CheckedType?,
    ): Set<String> {
        val declared = declarations.links.filter { it.definition == definition || catalog.isNominalSubtype(definition, it.definition) }
        return declared.flatMapTo(linkedSetOf()) { link -> link.outputs.map { it.name } } + type?.let(::outputs).orEmpty().map { it.name }
    }

    /**
     * What a formula at [place] of [entry] can read, which is of [type]: of all that is [arriving] and of what the entry gave
     * by then, whose links sit in the [linked] fields and whose changes [left] this.
     */
    fun readable(
        arriving: AvailableOutputs,
        entry: ResourceIdentity<*>,
        type: CheckedType,
        place: FormulaPlace,
        linked: Set<String?>,
        left: LeftByChanges,
    ): List<FormulaOutput> {
        val field = (place as? FormulaPlace.Field)?.name?.takeIf { it in linked }
        val dropped = field?.let { along(type.use.named?.definition, it, left).dropped }.orEmpty()
        return arriving.readable(entry, given(type, place, linked, left), dropped)
    }

    /**
     * What a resource of [type] gave by the time a formula at [place] of it runs, whose links sit in the [linked] fields and
     * whose changes [left] this. Null when it gave nothing on this visit yet, so what it gave on an earlier one is still there to read.
     */
    fun given(
        type: CheckedType,
        place: FormulaPlace,
        linked: Set<String?>,
        left: LeftByChanges = LeftByChanges.NOTHING,
    ): Set<DeclaredOutput>? =
        when (place) {
            FormulaPlace.Changes -> {
                given(type, linked)
            }

            is FormulaPlace.Behind -> {
                null
            }

            is FormulaPlace.Field -> {
                place.name?.let { field ->
                    supplied(
                        type,
                        field,
                        if (field in
                            linked
                        ) {
                            left
                        } else {
                            LeftByChanges.NOTHING
                        },
                    ).takeIf { it.isNotEmpty() || field in linked }
                }
            }
        }

    /**
     * What a resource of [type] gave once its action was done, whichever of its links it then goes on through: certain when
     * every one of them declares it. A link in one of the [linked] fields that declares nothing leaves nothing certain, since
     * going on through it alone gives nothing. Links that give only after the changes do not count.
     */
    fun given(
        type: CheckedType,
        linked: Set<String?>,
    ): Set<DeclaredOutput> {
        val definitions = (listOfNotNull(type.use.named) + type.schema.ancestors).mapTo(hashSetOf()) { it.definition }
        val after = declarations.afterChanges.filter { it.definition in definitions }.mapTo(hashSetOf()) { it.field }
        val declaring = declarations.links.filter { it.definition in definitions }.map { it.field }
        val fields = (declaring + linked).toSet().filter { it !in after }
        return fields.map { field -> field?.let { outputs(type, it) }.orEmpty() }.reduceOrNull(Set<DeclaredOutput>::intersect).orEmpty()
    }

    /**
     * What a chain can carry on arrival at each of [entries] and at everything [links] connect. [stop] says what each is,
     * null for one that is gone. One whose type is not known yet supplies nothing.
     */
    fun analyse(
        entries: Collection<ResourceIdentity<*>>,
        links: Collection<ChainLink>,
        stop: (ResourceIdentity<*>) -> ChainStop?,
    ): ChainOutputs {
        val stops = (entries + links.flatMap { listOf(it.source, it.target) }).distinct().associateWith(stop)
        return ChainOutputs.analyse(
            entries = stops.keys,
            starts = stops.filterValues { it != null && (it.isBorder || begins(it.definition)) }.keys,
            links = links,
            inputsOf = { stops[it]?.inputs.orEmpty() },
            droppedOf = { source, field -> stops[source]?.let { along(it.definition, field, it.left).dropped }.orEmpty() },
        ) { source, field -> stops[source]?.let { stop -> stop.type?.let { supplied(it, field, stop.left) } }.orEmpty() }
    }

    private fun TypeTemplate.appliedIn(applied: NamedTypeUse): TypeUse =
        checkNotNull(toUse { key -> applied.arguments.getOrNull(key.index).takeIf { key.owner == applied.definition } }) {
            "An output of ${applied.definition} has a type parameter that is not its own."
        }
}

/** What a creator wrote as these changes, or null when they are no formula. */
private fun DataValue.changes(): StoredFormula? {
    val computed = (this as? DataValue.NamedWrapper)?.value?.payload as? DataValue.RecordWrapper
    return computed?.field("formula")?.storedFormula()
}

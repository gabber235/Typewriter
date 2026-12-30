package com.typewritermc.formula.values

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.discovery.LiteralName
import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.books.IsReused
import com.typewritermc.formula.books.bookUsedBy
import com.typewritermc.formula.books.isReusable
import com.typewritermc.formula.books.shownOf
import com.typewritermc.formula.books.usedBookType
import com.typewritermc.formula.chain.FormulaPlace
import com.typewritermc.formula.chain.ownField
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.check.FormulaEnvironment
import com.typewritermc.formula.check.FormulaOutput
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.check.ReadPart
import com.typewritermc.formula.check.ReferencedValue
import com.typewritermc.formula.check.readType
import com.typewritermc.formula.execution.HoldsOf
import com.typewritermc.formula.execution.VariableHolds
import com.typewritermc.formula.execution.rowType
import com.typewritermc.formula.execution.thingType
import com.typewritermc.formula.execution.variableKeys
import com.typewritermc.formula.execution.variableOfThing
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.catalog.resolve
import com.typewritermc.types.field
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import skirout.editor.v1.catalog.DeclarationStatus
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import com.typewritermc.formula.books.bookOfUse as usedBookOf
import com.typewritermc.types.ResourceId as AuthorResourceId

/**
 * What the checker asks a source about the formula at [at], which sits at [place] of its entry. Built per query
 * run on [reads], so every read lands on that query: types through the reader's own catalog, names through the source's
 * lookup, and what a name gives through [NamedAs].
 */
class SourceFormulaEnvironment(
    private val at: ValueLocation?,
    private val reads: QueryReads<ValueSource>,
    private val values: ValueReads = valuesOf(reads),
    private val place: FormulaPlace = FormulaPlace.of(at?.path),
) : FormulaEnvironment {
    private val checked = values.catalog

    override fun resolve(use: TypeUse): Resolution<CheckedType> = checked.resolve(use)

    override fun expand(use: TypeUse): TypeUse = checked.expand(use)

    override fun unappliedType(definition: TypeDefinitionId): Resolution<ResourceType> =
        checked.authoredTypeOf(TypeSelection.of(definition))

    override fun inScope(name: String): List<AuthorResourceId> =
        if (at ==
            null
        ) {
            emptyList()
        } else {
            values.names(at, name).map { it.toResourceId() }
        }

    override fun inBook(
        book: String,
        name: String,
    ): List<AuthorResourceId>? = at?.let { values.namesInBook(it, book, name) }?.map { it.toResourceId() }

    override fun bookOf(target: AuthorResourceId): String? = at?.let { values.bookOf(it, target.toSkir()) }

    override fun functions(name: String): List<FormulaFunction> = values.functions[name].orEmpty()

    override fun reference(target: AuthorResourceId): ReferencedValue? {
        if (at == null) return null
        val type = reads.read(NamedAs(target.toSkir())) ?: return null
        if (bookOfUse(type) == target) return ReferencedValue(type, isBook = true)
        if (!values.hasRows(target.toSkir())) return ReferencedValue(type)
        val fields = (reads.read(HoldsOf(target.toSkir())) as? VariableHolds.Things)?.fields?.associate { it.name to it.type }
        val given = values.isGiven(target.toSkir())
        val row = if (fields == null) rowType(target.toSkir()) else type
        val keys = values.variableKeys(target).associate { it.name to it.type }
        return ReferencedValue(type, keys, row.takeUnless { given }, fields, ofGame = given)
    }

    override fun isComputed(target: AuthorResourceId): Boolean =
        values.export(target.toSkir())?.let { reads.read(FormulasIn(it)).isNotEmpty() } == true

    override fun thingOf(type: TypeUse): AuthorResourceId? = variableOfThing(type)?.toResourceId()

    override fun bookOfUse(type: TypeUse): AuthorResourceId? = usedBookOf(type)?.toResourceId()

    override fun reusedIn(target: AuthorResourceId): AuthorResourceId? =
        reads
            .read(OwnerChain(target.toSkir()))
            .lastOrNull { reads.read(IsReused(it)) }
            ?.toResourceId()

    override val standsIn: AuthorResourceId? get() = at?.resource?.toResourceId()

    override fun isInside(book: AuthorResourceId): Boolean =
        at != null && (at.resource == book.toSkir() || book.toSkir() in reads.read(OwnerChain(at.resource)))

    override fun shownOf(book: AuthorResourceId): Map<String, List<AuthorResourceId>> =
        values.shownOf(book.toSkir()).mapValues { (_, entries) -> entries.map { it.toResourceId() } }

    override fun catalogTypeNamed(name: String): List<CatalogType> = values.typeNames[name].orEmpty()

    override fun extensions(): Set<ExtensionName> = values.typeExtensions

    override fun typeValue(target: AuthorResourceId): TypeUse? = if (at == null) null else reads.read(TypeValueOf(target.toSkir()))

    override fun outputs(): List<FormulaOutput> = if (at == null) emptyList() else values.outputs(at.resource, place)

    override fun nameOf(id: AuthorResourceId): String? {
        val stored = (values.value(ValueLocation.of(id.toSkir()).field("name")) as? Availability.Available)?.value
        return (stored as? DataValue.StringValueWrapper)?.value
    }

    override fun keptType(output: OutputName): TypeUse? = reads.read(KeptTypes(output.producer.toSkir()))[output.output]

    override fun known(): Map<ReadPart, TypeUse> = if (at == null) emptyMap() else reads.read(KnownAt(at))

    override fun outputNames(producer: AuthorResourceId): Set<String> =
        if (at == null) emptySet() else values.outputNames(producer.toSkir())

    override fun literal(
        domain: String,
        name: String,
    ): LiteralName? = values.literals.find(domain, name)

    override fun isMissing(id: TypeDefinitionId): Boolean = checked.definition(id) is DeclarationStatus.UnavailableWrapper
}

/** What [reads]' source gives the running query to read through. */
@OptIn(com.typewritermc.formula.graph.UntrackedEnvironment::class)
fun valuesOf(reads: QueryReads<ValueSource>): ValueReads = reads.environment.values(reads)

/**
 * What naming [resource] gives: the type of its exported field, each Var in it reading as its value, the thing of a variable
 * with fields, a use of its book for what is one and for a reusable book itself, or a Ref to its type. Null when it is gone.
 */
data class NamedAs(
    override val resource: ResourceId,
) : ResourceKey(),
    Query<ValueSource, TypeUse?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): TypeUse? {
        val values = valuesOf(reads)
        val checked = values.resourceType(resource) ?: return null
        if (values.hasRows(resource)) {
            return when (val holds = reads.read(HoldsOf(resource))) {
                is VariableHolds.One -> holds.type
                is VariableHolds.Things -> thingType(resource)
                null -> null
            }
        }
        val used = resource.takeIf { values.isReusable(it) } ?: values.bookUsedBy(resource)
        used?.let { return usedBookType(it) }
        val export = values.export(resource) ?: return CONTENT_REFERENCE.use(listOf(checked.use))
        return checked.fieldType(export.path.segments)?.let(::readType)
    }
}

/** The type a resource's exported field holds plainly, or null when it holds a formula or no type. */
data class TypeValueOf(
    override val resource: ResourceId,
) : ResourceKey(),
    Query<ValueSource, TypeUse?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): TypeUse? {
        val values = valuesOf(reads)
        val export = values.export(resource) ?: return null
        val stored = (values.value(export) as? Availability.Available)?.value ?: return null
        val plain = (stored as? DataValue.NamedWrapper)?.takeIf { it.value.actualType.definition == VAR_VALUE }
        val value = plain?.let { (it.value.payload as? DataValue.RecordWrapper)?.field("value") } ?: stored
        return (value.unwrapNamed() as? DataValue.TypeUseWrapper)?.value
    }
}

private val VAR_VALUE: TypeDefinitionId = VarValueDefinition.id

/** The definition of `Ref<T>` as content writes it. */
private val CONTENT_REFERENCE: TypeDefinitionId = ContentReferences.Source.Definition.id

/** The declared type of the field at [segments] inside this record type, following record fields only. */
fun CheckedType.fieldType(segments: List<PathSegment>): TypeUse? {
    var current: CheckedType = this
    var type: TypeUse? = null
    segments.forEachIndexed { index, segment ->
        val name = (segment as? PathSegment.FieldWrapper)?.value?.name ?: return null
        val record = current.schema.representation as? ResolvedRepresentation.RecordWrapper ?: return null
        type = record.value.fields
            .firstOrNull { it.key == name }
            ?.type ?: return null
        if (index < segments.lastIndex) current = (current.resolve(type!!) as? Resolution.Ready)?.value ?: return null
    }
    return type
}

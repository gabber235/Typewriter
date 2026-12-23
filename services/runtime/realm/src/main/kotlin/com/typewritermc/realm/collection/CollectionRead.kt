package com.typewritermc.realm.collection

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.LocatedPortableValue
import com.typewritermc.authoring.ValueReplacement
import com.typewritermc.authoring.locate
import com.typewritermc.authoring.locateEffective
import com.typewritermc.authoring.writeField
import com.typewritermc.expression.DefaultExpressionEvaluator
import com.typewritermc.expression.ExpressionBindings
import com.typewritermc.expression.ExpressionValueReader
import com.typewritermc.expression.operations.CatalogPortableTypes
import com.typewritermc.expression.operations.portableCompare
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.CapturedAuthoringReads
import com.typewritermc.realm.authoring.SearchMatch
import com.typewritermc.realm.authoring.SearchQuery
import com.typewritermc.realm.search.resourcesAmong
import com.typewritermc.types.ResourceIdDefinition
import com.typewritermc.types.actualType
import com.typewritermc.types.canonicalValueKey
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.apply
import com.typewritermc.types.catalog.instanceArguments
import com.typewritermc.types.field
import com.typewritermc.types.fieldMap
import com.typewritermc.types.named
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import skirout.editor.v1.expression.EvaluationBudget
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.presentation.PresentationCollectionDefinition
import skirout.editor.v1.presentation.PresentationCollectionProjection
import skirout.editor.v1.presentation.PresentationCollectionProjectionValue
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ExpressionBindingId
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** One order of a view: rows by the value of [by], and rows where it has none after every row that has one. */
internal data class CollectionOrder(
    val by: ExpressionNode,
    val descending: Boolean = false,
)

/**
 * Which rows of a collection to read, and in what order. [among] keeps the rows of those resources, where null keeps every
 * row. [where] and [order] read the bindings the collection declares and what [inputs] holds.
 * [search] keeps the rows whose resource matches its words, as a search over every resource matches them. Rows follow
 * [order] when it is given, otherwise how well they match, and rows equal under that follow their key. [from] and [limit]
 * take a range of the ordered rows.
 */
internal data class CollectionView(
    val among: Set<ResourceId>? = null,
    val where: ExpressionNode? = null,
    val inputs: Map<ExpressionBindingId, DataValue> = emptyMap(),
    val search: String = "",
    val order: List<CollectionOrder> = emptyList(),
    val from: Int = 0,
    val limit: Int,
) {
    init {
        require(from >= 0) { "A collection range cannot start before the first row." }
        require(limit > 0) { "A collection range must ask for at least one row." }
    }
}

internal data class CollectionRow(
    val key: DataValue,
    val resource: ResourceId,
    val value: DataValue,
    val selectable: Boolean,
)

/** The rows of the asked range, and how many rows the view has in [total]. */
internal data class CollectionRange(
    val rows: List<CollectionRow>,
    val total: Int,
)

/** A collection or view whose declaration does not give each of its rows a value and a key of its own. */
internal class InvalidCollection(
    message: String,
) : IllegalArgumentException(message)

/**
 * Reads [view] of the resources [definition] declares, as this authoring view holds them: a view with a caller's unsaved
 * edits answers with those edits. Restriction, search and order run over every row before the range is taken, so a range
 * never misses a row that belongs in it. Search a captured view, since the first search of a saved view prepares the text of
 * every resource.
 */
internal fun AuthoringView.readCollection(
    definition: PresentationCollectionDefinition,
    view: CollectionView,
): CollectionRange {
    val projection = definition.projection ?: throw InvalidCollection("The collection ${definition.sourceId} does not read resources.")
    val rows = ProjectedRows(this, definition, projection, view.inputs)
    val query = SearchQuery.of(view.search)
    val texts = if (query == null) emptyMap() else searchTexts
    val candidates =
        resourcesAmong(view.among).mapNotNull { (id, record) ->
            // Matched first, since a row that is not found needs no projection.
            val match = if (query == null) null else query.match(texts.getValue(id)) ?: return@mapNotNull null
            val row = rows.row(id, record) ?: return@mapNotNull null
            if (view.where != null && !row.holds(view.where)) return@mapNotNull null
            OrderedRow(row, row.key(), view.order.map { row.valueOf(it.by) }, match)
        }
    val keys = hashSetOf<String>()
    if (!candidates.all { keys.add(it.identity) }) {
        throw InvalidCollection("Two rows of the collection ${definition.sourceId} have the same key.")
    }
    return CollectionRange(
        rows =
            candidates
                .sortedWith((if (view.order.isEmpty()) MATCH_ORDER else rowOrder(view.order)).then(keyOrder(candidates)))
                .drop(view.from)
                .take(view.limit)
                .map { CollectionRow(it.key, it.row.resource, it.row.value, it.row.holds(definition.selectability)) },
        total = candidates.size,
    )
}

private class OrderedRow(
    val row: ProjectedRow,
    val key: DataValue,
    val ordered: List<DataValue?>,
    /** How the row's resource matches the search, or null when the view searches for nothing. */
    val match: SearchMatch?,
) {
    val identity: String = key.canonicalValueKey()
}

/** The best match first; without a search every row is equal here. */
private val MATCH_ORDER: Comparator<OrderedRow> = compareBy(nullsLast()) { it.match }

private fun rowOrder(order: List<CollectionOrder>): Comparator<OrderedRow> =
    order
        .mapIndexed { index, by ->
            val present = Comparator<DataValue> { left, right -> portableCompare(left, right) }
            val directed = if (by.descending) present.reversed() else present
            compareBy<OrderedRow, DataValue?>(nullsLast(directed)) { it.ordered[index] }
        }.fold(Comparator<OrderedRow> { _, _ -> 0 }) { earlier, later -> earlier.then(later) }

/**
 * Orders [rows] by key: scalar keys of one kind by their value, as a reader expects, and any others by the text that
 * identifies them, which no two rows share.
 */
private fun keyOrder(rows: List<OrderedRow>): Comparator<OrderedRow> {
    val byIdentity = compareBy<OrderedRow> { it.identity }
    val kind = rows.mapTo(hashSetOf()) { it.key.unwrapNamed()::class }.singleOrNull()
    if (kind !in ORDERED_KEYS) return byIdentity
    return Comparator<OrderedRow> { left, right -> portableCompare(left.key, right.key) }.then(byIdentity)
}

private val ORDERED_KEYS =
    setOf(
        DataValue.StringValueWrapper::class,
        DataValue.IntegerWrapper::class,
        DataValue.DecimalWrapper::class,
        DataValue.FloatWrapper::class,
        DataValue.BooleanWrapper::class,
        DataValue.TimestampWrapper::class,
        DataValue.DurationWrapper::class,
    )

/** Turns resources into the rows [definition] declares, and evaluates its expressions over them. */
private class ProjectedRows(
    private val view: AuthoringView,
    private val definition: PresentationCollectionDefinition,
    private val projection: PresentationCollectionProjection,
    private val inputs: Map<ExpressionBindingId, DataValue>,
) {
    private val catalog: CheckedCatalog = view.catalog.checked
    private val reads = CapturedAuthoringReads(view)
    private val evaluator =
        DefaultExpressionEvaluator(
            ExpressionValueReader { error("Collection expressions read their row as a local value.") },
            CatalogPortableTypes(catalog),
        )

    /** The row of [resource], or null when the collection does not list resources of its type. */
    fun row(
        resource: ResourceId,
        record: AuthoringRecord,
    ): ProjectedRow? {
        val arguments = catalog.instanceArguments(record.configuration, projection.root) ?: return null
        val projected = project(resource, record)
        val type = (definition.rowBinding.type.apply(arguments) as? Resolution.Ready)?.value
        return ProjectedRow(this, resource, if (type == null) projected else catalog.completed(projected, type))
    }

    fun evaluate(
        expression: ExpressionNode,
        row: ProjectedRow,
    ): DataValue? {
        // Added last, so no input can stand in for the row or its resource.
        val locals: Map<ExpressionBindingId, DataValue> =
            inputs +
                mapOf(
                    definition.rowBinding.id to row.value,
                    projection.resourceBinding.id to
                        DataValue.named(ResourceIdDefinition.use, DataValue.StringValueWrapper(row.resource.value)),
                )
        val result = with(reads) { evaluator.evaluateScoped(expression, ExpressionBindings(emptyMap()), locals, ROW_BUDGET) }
        return when (result) {
            is Availability.Available -> result.value.takeUnless { it.unwrapNamed() == DataValue.NULL }
            is Availability.Unavailable -> null
            is Availability.Failed -> throw InvalidCollection("The collection ${definition.sourceId}: ${result.diagnostic.message}")
        }
    }

    fun keyOf(row: ProjectedRow): DataValue =
        evaluate(definition.key, row) ?: throw InvalidCollection("A row of the collection ${definition.sourceId} has no key.")

    private fun project(
        resource: ResourceId,
        record: AuthoringRecord,
    ): DataValue =
        projection.fields.fold(DataValue.record() as DataValue) { row, field ->
            val value =
                when (val source = field.source) {
                    is PresentationCollectionProjectionValue.ContentWrapper -> {
                        val located = record.locateEffective(ValueLocation(resource = resource, path = source.value), catalog)
                        (located as? LocatedPortableValue.Value)?.value ?: DataValue.UNFILLED
                    }

                    is PresentationCollectionProjectionValue.LiteralWrapper -> {
                        source.value
                    }

                    else -> {
                        throw InvalidCollection("The collection ${definition.sourceId} has a field of an unknown kind.")
                    }
                }
            if (field.target.segments.isEmpty()) value else row.writing(field.target, value)
        }

    private fun DataValue.writing(
        target: ValuePath,
        value: DataValue,
    ): DataValue {
        val parents = (1 until target.segments.size).map { ValuePath(segments = target.segments.take(it)) }
        val prepared =
            parents.fold(
                this,
            ) { row, parent -> if (row.locate(parent) is LocatedPortableValue.Value) row else row.put(parent, DataValue.record()) }
        return prepared.put(target, value)
    }

    private fun DataValue.put(
        target: ValuePath,
        value: DataValue,
    ): DataValue =
        (writeField(target, value) as? ValueReplacement.Replaced)?.value
            ?: throw InvalidCollection("The collection ${definition.sourceId} writes a field its row cannot hold.")
}

private class ProjectedRow(
    private val rows: ProjectedRows,
    val resource: ResourceId,
    val value: DataValue,
) {
    fun key(): DataValue = rows.keyOf(this)

    fun valueOf(expression: ExpressionNode): DataValue? = rows.evaluate(expression, this)

    /** Whether [condition] is true here; a condition over a value nobody filled in is not. */
    fun holds(condition: ExpressionNode): Boolean =
        when (val value = valueOf(condition)?.unwrapNamed()) {
            null -> false
            is DataValue.BooleanWrapper -> value.value
            else -> throw InvalidCollection("A collection condition is not a yes or no value.")
        }
}

/** [value] as a value of [type]: named as its type, with every field the type declares and nobody filled in marked unfilled. */
private fun CheckedCatalog.completed(
    value: DataValue,
    type: TypeUse,
): DataValue =
    when {
        value == DataValue.UNFILLED || value == DataValue.NULL -> value
        type is TypeUse.NullableWrapper -> completed(value, type.value.value)
        value is DataValue.NamedWrapper -> completedNamed(value.payload, value.actualType)
        type is TypeUse.NamedWrapper -> completedNamed(value, type.value)
        else -> value
    }

private fun CheckedCatalog.completedNamed(
    payload: DataValue,
    type: NamedTypeUse,
): DataValue {
    val fields = (resolve(type.use) as? Resolution.Ready)?.value?.schema?.fields
    if (payload !is DataValue.RecordWrapper || fields == null) return DataValue.named(type, payload)
    return DataValue.named(
        type,
        // A field the type stopped declaring stays, since the author's value is still stored.
        DataValue.record(
            fields.associate { it.key to completed(payload.field(it.key) ?: DataValue.UNFILLED, it.type) } +
                payload.value.fieldMap.filterKeys { name -> fields.none { it.key == name } },
        ),
    )
}

/** What the expressions of one row may cost, so one row cannot hold up the whole collection. */
private val ROW_BUDGET = EvaluationBudget(maxSteps = 10_000, maxCollectionItems = 10_000)

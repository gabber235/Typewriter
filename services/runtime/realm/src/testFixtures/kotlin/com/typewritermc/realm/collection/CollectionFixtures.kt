package com.typewritermc.realm.collection

import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.authoring.with
import com.typewritermc.realm.authoring.TEST_TYPE
import com.typewritermc.realm.authoring.record
import com.typewritermc.types.ResourceIdDefinition
import com.typewritermc.types.integer
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.template
import io.kotest.property.Arb
import io.kotest.property.PropTestConfig
import io.kotest.property.arbitrary.arbitrary
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.expression.OperationId
import skirout.editor.v1.presentation.BindingDeclaration
import skirout.editor.v1.presentation.PresentationCollectionDefinition
import skirout.editor.v1.presentation.PresentationCollectionProjection
import skirout.editor.v1.presentation.PresentationCollectionProjectionField
import skirout.editor.v1.presentation.PresentationCollectionProjectionValue
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ExpressionBindingId
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.random.Random

internal val ROW = ExpressionBindingId(value = "collection.things.row")
internal val RESOURCE = ExpressionBindingId(value = "collection.things.resource")

/** The field [name] of a row of [things]. */
internal fun rowField(name: String): ExpressionNode = ExpressionNode.createInput(binding = ROW, path = ValuePath.root.field(name))

/** Whether [value] orders after [other]. */
internal fun isAfter(
    value: ExpressionNode,
    other: DataValue,
): ExpressionNode = isAfter(value, ExpressionNode.LiteralWrapper(other))

/** Whether [value] orders after what [other] evaluates to. */
internal fun isAfter(
    value: ExpressionNode,
    other: ExpressionNode,
): ExpressionNode =
    call(
        "value.equals",
        call("value.compare", value, other),
        ExpressionNode.LiteralWrapper(DataValue.integer(1)),
    )

internal fun call(
    operation: String,
    vararg arguments: ExpressionNode,
): ExpressionNode =
    ExpressionNode.createCall(operation = OperationId(value = operation), typeArguments = emptyList(), arguments = arguments.toList())

/** Every resource of the test type with its name and count, keyed by [key], its resource ID by default. */
internal fun things(
    key: ExpressionNode = ExpressionNode.createInput(binding = RESOURCE, path = ValuePath.root),
): PresentationCollectionDefinition =
    PresentationCollectionDefinition(
        sourceId = "things",
        rowBinding = BindingDeclaration(id = ROW, type = TEST_TYPE.template()),
        key = key,
        selectability = isAfter(rowField("count"), DataValue.integer(0)),
        relations = emptyList(),
        projection =
            PresentationCollectionProjection(
                root = TEST_TYPE.namedTemplate(),
                resourceBinding = BindingDeclaration(id = RESOURCE, type = ResourceIdDefinition.id.template()),
                fields = listOf("name", "count").map(::copied),
            ),
    )

private fun copied(name: String) =
    PresentationCollectionProjectionField(
        target = ValuePath.root.field(name),
        source = PresentationCollectionProjectionValue.ContentWrapper(ValuePath.root.field(name)),
    )

/** What a test thing holds; an author has not filled in a null [name] yet. */
internal data class Thing(
    val name: String?,
    val count: Int,
) {
    val record: AuthoringRecord
        get() = record(name.orEmpty(), count).let { if (name == null) it.with("name", DataValue.UNFILLED) else it }
}

internal fun Map<String, Thing>.records(): Map<ResourceId, AuthoringRecord> =
    entries.associate { (id, thing) -> ResourceId(value = id) to thing.record }

/** Unsaved edits over saved things, and one view of the things they leave. */
internal data class CollectionCase(
    val edited: Map<String, Thing>,
    val removed: Set<String>,
    val countAbove: Int?,
    val nameAfter: String?,
    val search: String,
    val byName: Boolean?,
    val descending: Boolean,
    val from: Int,
    val limit: Int,
) {
    val view: CollectionView
        get() {
            val restrictions =
                listOfNotNull(
                    countAbove?.let { isAfter(rowField("count"), DataValue.integer(it.toLong())) },
                    nameAfter?.let { isAfter(rowField("name"), DataValue.StringValueWrapper(it)) },
                )
            return CollectionView(
                where = restrictions.reduceOrNull { left, right -> ExpressionNode.createAnd(left = left, right = right) },
                order = listOfNotNull(byName?.let { CollectionOrder(rowField(if (it) "name" else "count"), descending) }),
                search = search,
                from = from,
                limit = limit,
            )
        }

    /**
     * The things this view shows of [saved], found by scanning them all without the realm. No thing has a display name, so
     * all matches rank alike.
     */
    fun scan(saved: Map<String, Thing>): List<String> {
        val matching =
            (saved + edited - removed).entries.filter { (id, thing) ->
                "$id ${thing.name.orEmpty()}".contains(search.trim(), ignoreCase = true) &&
                    (countAbove == null || thing.count > countAbove) &&
                    (nameAfter == null || (thing.name != null && thing.name > nameAfter))
            }
        val byKey = compareBy<Map.Entry<String, Thing>> { it.key }
        val value: (Map.Entry<String, Thing>) -> Comparable<*>? = { if (byName == true) it.value.name else it.value.count }
        val ordered = if (descending) compareByDescending(value) else compareBy(value)
        return matching
            .sortedWith(if (byName == null) byKey else compareBy<Map.Entry<String, Thing>> { value(it) == null }.then(ordered).then(byKey))
            .map { it.key }
    }
}

/** Fixed seed and count, so every run replays the same views; change them only on purpose. */
internal val collectionCaseConfig = PropTestConfig(seed = 6_120_448_917L, iterations = 200)

/** Names and counts come from small domains, so rows often tie and only their key decides. */
internal fun Random.thing() = Thing(name = listOf(null, "a", "b", "B", "é", "z")[nextInt(6)], count = nextInt(4))

internal fun collectionCases(saved: Map<String, Thing>): Arb<CollectionCase> =
    arbitrary { source ->
        val random = source.random
        val removed = saved.keys.filter { random.nextInt(4) == 0 }.toSet()
        val edited = (saved.keys - removed + setOf("new-1", "new-2", "new-3")).filter { random.nextInt(3) == 0 }
        CollectionCase(
            edited = edited.associateWith { random.thing() },
            removed = removed,
            countAbove = random.nextInt(4).takeIf { it < 3 },
            nameAfter = listOf(null, null, "a", "b")[random.nextInt(4)],
            search = listOf("", " ", "b", "É", "NEW", "thing-1")[random.nextInt(6)],
            byName = listOf(null, true, false)[random.nextInt(3)],
            descending = random.nextBoolean(),
            from = random.nextInt(6),
            limit = random.nextInt(1, 8),
        )
    }

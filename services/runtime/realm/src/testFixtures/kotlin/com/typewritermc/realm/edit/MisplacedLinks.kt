package com.typewritermc.realm.edit

import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.with
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import io.kotest.property.Arb
import io.kotest.property.PropTestConfig
import io.kotest.property.arbitrary.arbitrary
import io.kotest.property.arbitrary.list
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.random.Random

/** A node record holding one link at [at], a place the node type does not declare for that link's endpoint. */
internal data class MisplacedLink(
    val record: AuthoringRecord,
    val at: ValuePath,
)

/** The node catalog with every relation, so each endpoint a misplaced link names is known and the link reaches its slot. */
internal val everyNodeRelation = nodeCatalog(pairRelation(), parentRelation(), manyRelation(), nestedRelation(), holdingRelation())

/** Fixed seed and count, so every run replays the same records; change them only on purpose. */
internal val misplacedLinkConfig = PropTestConfig(seed = 7_204_119_853L, iterations = 4)

/**
 * Batches of nodes, each holding one link to [target] at a place its type does not declare for it: a link field or list
 * item declared for another endpoint, the text field, a field the node does not declare, or one its wrapper does not.
 */
internal fun misplacedLinks(target: ResourceId): Arb<List<MisplacedLink>> =
    Arb.list(arbitrary { it.random.misplacedLink(target) }, 15..15)

private val ITEM = ItemId(value = "misplaced")

/** Each place a link can sit in a node, the endpoint the node type declares there or null, and the node holding it. */
private val PLACES: List<Triple<ValuePath, EndpointId?, (DataValue) -> AuthoringRecord>> =
    listOf(
        Triple(path("first"), PAIR_FIRST) { node(first = it) },
        Triple(path("second"), PAIR_SECOND) { node(second = it) },
        Triple(path("parent"), PARENT_SECOND) { node(parent = it) },
        Triple(path("nestedSecond"), NESTED_SECOND) { node(nestedSecond = it) },
        Triple(path("wrapper").field("inner"), NESTED_FIRST) { node(wrapper = wrapper(it)) },
        Triple(path("children").item(ITEM), PARENT_FIRST) { node(children = listOf(ListItem(id = ITEM, value = it))) },
        Triple(path("manyFirst").item(ITEM), MANY_FIRST) { node(manyFirst = listOf(ListItem(id = ITEM, value = it))) },
        Triple(path("manySecond").item(ITEM), MANY_SECOND) { node(manySecond = listOf(ListItem(id = ITEM, value = it))) },
        Triple(path("label"), null) { node().with("label", it) },
        Triple(path("extra"), null) { node().with("extra", it) },
        Triple(path("wrapper").field("extra"), null) {
            node(wrapper = DataValue.named(WRAPPER.namedUse(), DataValue.record(mapOf("inner" to DataValue.UNFILLED, "extra" to it))))
        },
    )

private fun Random.misplacedLink(target: ResourceId): MisplacedLink {
    val (at, declared, holding) = PLACES[nextInt(PLACES.size)]
    val endpoints = ENDPOINTS - setOfNotNull(declared)
    return MisplacedLink(holding(link(endpoints[nextInt(endpoints.size)], target)), at)
}

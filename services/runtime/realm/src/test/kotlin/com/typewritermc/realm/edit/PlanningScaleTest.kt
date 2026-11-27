package com.typewritermc.realm.edit

import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.realm.testing.viewStore
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.ContentTypes
import com.typewritermc.types.catalog.Resolution
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.longs.shouldBeLessThanOrEqual
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.atomic.AtomicLong

val PlanningScaleTest by testSuite {
    test("planning a child added to a parent asks for type work linear in how many children the parent owns") {
        val atHundred = typeWorkOfAdding(children = 100)
        val atTwoHundred = typeWorkOfAdding(children = 200)
        val atFourHundred = typeWorkOfAdding(children = 400)
        println("type work of planning an added child: 100 children $atHundred, 200 $atTwoHundred, 400 $atFourHundred")

        // Linear work grows by the same amount for each child; work squared in the children grows twice as fast each
        // time the parent doubles.
        atFourHundred - atTwoHundred shouldBeLessThanOrEqual 2 * (atTwoHundred - atHundred)
    }
}

/**
 * The type resolutions planning one added child asks of the catalog, on a parent that owns [children] children
 * through its `children` list and is owned itself, so the plan is accepted.
 */
private fun typeWorkOfAdding(children: Int): Long {
    val top = ResourceId(value = "top")
    val parent = ResourceId(value = "parent")
    val owned = (0 until children).map { ResourceId(value = "child_$it") }
    val added = ResourceId(value = "added")
    val seed =
        mapOf(top to node(children = listOf(ownedItem(parent))), parent to node(children = owned.map(::ownedItem))) +
            owned.associateWith { node() }
    val resolves = AtomicLong()
    val lease = CountingLease(nodeCatalog(parentRelation(families = OWNERSHIP_FAMILY)).lease(), resolves)
    return viewStore(lease, seed).use { views ->
        views.read { view ->
            val edit =
                PreparedEdit(
                    catalog = view.catalog.generation,
                    expectations = emptyList(),
                    intents =
                        listOf(
                            EditIntent.createCreateResource(id = added, record = node()),
                            EditIntent.createInsert(at = at(parent, "children"), after = null, item = ownedItem(added)),
                        ),
                )
            resolves.set(0)
            AuthoringMutationPlanner(view).plan(edit).shouldBeInstanceOf<MutationPlanningResult.Accepted>()
            resolves.get()
        }
    }
}

/** A `children` item owning [child], with no link back from the child. */
private fun ownedItem(child: ResourceId) = ListItem(id = ItemId(value = child.value), value = link(PARENT_FIRST, child))

/** [inner] with every catalog its checked catalog stages counting the types they are asked to resolve on [resolves]. */
private class CountingLease(
    inner: AuthoringCatalogLease,
    resolves: AtomicLong,
) : AuthoringCatalogLease by inner {
    override val checked: CheckedCatalog = CountingCatalog(inner.checked, resolves)
}

private class CountingCatalog(
    private val inner: CheckedCatalog,
    private val resolves: AtomicLong,
) : CheckedCatalog by inner {
    override fun resolve(candidate: TypeUse): Resolution<CheckedType> = inner.resolve(candidate).also { resolves.incrementAndGet() }

    override fun withContent(source: ContentTypes): CheckedCatalog = CountingCatalog(inner.withContent(source), resolves)
}

package com.typewritermc.realm.edit

import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.authoring.GraphWorkRecorder
import com.typewritermc.realm.authoring.ResourceValueMapper
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.realm.testing.viewStore
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.ContentTypes
import com.typewritermc.types.catalog.Resolution
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.atomic.AtomicLong

/**
 * The type resolutions planning one added child asks of the catalog, on a parent that owns [children] children
 * through its `children` list and is owned itself, so the plan is accepted.
 */
internal fun typeWorkOfAdding(children: Int): Long {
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
            view
                .propose(edit, GraphOperation.PREVIEW_JUDGE)
                .shouldBeInstanceOf<Proposal.Accepted>()
                .view.catalog
                .close()
            resolves.get()
        }
    }
}

/**
 * The graph steps judging one added child takes, on a parent that owns [children] children through its `children` list
 * and is owned itself. One save judged before it settles what any save reads on the live graph, so the count is the
 * second save's own.
 */
internal fun judgeWorkOfAdding(children: Int): Long {
    val top = ResourceId(value = "top")
    val parent = ResourceId(value = "parent")
    val owned = (0 until children).map { ResourceId(value = "child_$it") }
    val seed =
        mapOf(top to node(children = listOf(ownedItem(parent))), parent to node(children = owned.map(::ownedItem))) +
            owned.associateWith { node() }
    val judged = AtomicLong()
    val recorder =
        GraphWorkRecorder { operation, work ->
            if (operation ==
                GraphOperation.COMMIT_JUDGE
            ) {
                work.counts().run { judged.addAndGet(computed + cleaned + dirtied + walked + read) }
            }
        }

    return viewStore(nodeCatalog(parentRelation(families = OWNERSHIP_FAMILY)).lease(), seed, recorder = recorder).use { views ->
        views.read { view ->
            fun adding(added: ResourceId) =
                PreparedEdit(
                    catalog = view.catalog.generation,
                    expectations = emptyList(),
                    intents =
                        listOf(
                            EditIntent.createCreateResource(id = added, record = node()),
                            EditIntent.createInsert(at = at(parent, "children"), after = null, item = ownedItem(added)),
                        ),
                )
            view
                .propose(adding(ResourceId(value = "warm")), GraphOperation.COMMIT_JUDGE)
                .shouldBeInstanceOf<Proposal.Accepted>()
                .view.catalog
                .close()
            judged.set(0)
            view
                .propose(adding(ResourceId(value = "added")), GraphOperation.COMMIT_JUDGE)
                .shouldBeInstanceOf<Proposal.Accepted>()
                .view.catalog
                .close()
            judged.get()
        }
    }
}

/**
 * The type resolutions finding what one `children` link of a parent may point at asks of the catalog, on a parent
 * that owns [children] children.
 */
internal fun typeWorkOfOneLinkTarget(children: Int): Long {
    val parent = ResourceId(value = "parent")
    val owned = (0 until children).map { ResourceId(value = "child_$it") }
    val record = node(children = owned.map(::ownedItem))
    val linked = owned.first()
    val link = occurrence(PARENT_FIRST, ValueLocation.of(parent, path("children").item(ItemId(value = linked.value))), linked)
    val resolves = AtomicLong()
    return nodeCatalog(parentRelation(families = OWNERSHIP_FAMILY)).lease().use { lease ->
        ResourceValueMapper.expectedTarget(link, record, CountingCatalog(lease.checked, resolves)).shouldNotBeNull()
        resolves.get()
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

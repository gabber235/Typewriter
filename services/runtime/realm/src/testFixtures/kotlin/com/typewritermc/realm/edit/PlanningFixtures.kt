package com.typewritermc.realm.edit

import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewDelta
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
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.catalog.RelationDeletePolicy
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread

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

/** What [underCommitStream] saw: the most graph work one counted operation took, per operation, and how many runs a commit overtook. */
internal class StreamRun(
    val mostWork: Map<GraphOperation, Long>,
    val overtaken: Int,
)

/**
 * Runs [block] [times] times, each on the saved view as it is when the run starts, of a parent that owns [children]
 * children through a relation that cascades a delete and is owned itself, so deleting the parent deletes them all. With
 * [streaming], another thread commits a label
 * edit of an unrelated resource, one after another, for as long as the runs take, so most runs start on the current view
 * and see a commit overtake it while they read.
 */
internal fun underCommitStream(
    children: Int,
    times: Int,
    streaming: Boolean,
    block: (view: AuthoringView, parent: ResourceId) -> Unit,
): StreamRun {
    val top = ResourceId(value = "top")
    val parent = ResourceId(value = "parent")
    val other = ResourceId(value = "other")
    val owned = (0 until children).map { ResourceId(value = "child_$it") }
    val seed =
        mapOf(
            top to node(children = childItems(parent)),
            parent to node(children = childItems(*owned.toTypedArray()), parent = ownedBy(top, parent)),
            other to node(),
        ) + owned.associateWith { node(parent = ownedBy(parent, it)) }
    val most = ConcurrentHashMap<GraphOperation, Long>()
    val recorder =
        GraphWorkRecorder { operation, work ->
            val total = work.counts().run { computed + cleaned + dirtied + walked + read }
            most.merge(operation, total, ::maxOf)
        }
    val catalog = nodeCatalog(parentRelation(RelationDeletePolicy.CASCADE, OWNERSHIP_FAMILY))
    return viewStore(catalog.lease(), seed, recorder = recorder).use { views ->
        val running = AtomicBoolean(streaming)
        val committer =
            thread {
                var edits = 0
                while (running.get()) {
                    views.install(views.prepare(AuthoringViewDelta(upsertedResources = mapOf(other to node(label = "edit ${edits++}")))))
                }
            }
        var overtaken = 0
        try {
            repeat(times) {
                views.capture().use { lease ->
                    block(lease.root, parent)
                    if (views.read { it } !== lease.root) overtaken++
                }
            }
        } finally {
            running.set(false)
            committer.join()
        }
        StreamRun(most.toMap(), overtaken)
    }
}

/** Reads whether [parent] sits on a cycle, proposes deleting it with its children, and judges that save again. */
internal fun readProposeAndJudge(
    view: AuthoringView,
    parent: ResourceId,
) {
    view.answers.counting(GraphOperation.PREPARATION) { work ->
        view.answers.onCycle(view, parent, RelationId(value = "parent_child"), work)
    } shouldBe false
    val edit =
        PreparedEdit(
            catalog = view.catalog.generation,
            expectations = emptyList(),
            intents = listOf(EditIntent.createDeleteResource(id = parent)),
        )
    val accepted = view.propose(edit, GraphOperation.PREVIEW_JUDGE).shouldBeInstanceOf<Proposal.Accepted>()
    accepted.view.catalog.use {
        view.answers
            .counting(GraphOperation.COMMIT_JUDGE) { work ->
                judgeSave(view, accepted.view, accepted.plan.resources, work)
            }.problems shouldBe emptyList()
    }
}

/**
 * Prepares, on [view], deleting [parent] with what it owns and then creating a resource `fresh`: two staged writes, the
 * first of which reads the graph for what the delete cascades through. Returns the resources the preparation staged.
 */
internal fun prepareDeleteThenCreate(
    view: AuthoringView,
    parent: ResourceId,
): Map<ResourceId, AuthoringRecord> {
    val session = AuthoringPlanningSession(view, invocationId = "stream")
    session.deleteAll(listOf(parent))
    session.append(EditIntent.createCreateResource(id = ResourceId(value = "fresh"), record = node()))
    session.finish()
    return session.resources.toMap()
}

/**
 * The graph work one preparation counts while it stages [writes] writes, each deleting one of [writes] children of a
 * parent that owns them through a relation that cascades a delete, so each reads the graph for what it cascades through.
 * With [commitBetween], another author commits a label edit of an unrelated resource between every two writes.
 */
internal fun stagingWork(
    writes: Int,
    commitBetween: Boolean,
): Long {
    val parent = ResourceId(value = "parent")
    val other = ResourceId(value = "other")
    val owned = (0 until writes).map { ResourceId(value = "child_$it") }
    val seed =
        mapOf(parent to node(children = childItems(*owned.toTypedArray())), other to node()) +
            owned.associateWith { node(parent = ownedBy(parent, it)) }
    val total = AtomicLong()
    val recorder =
        GraphWorkRecorder { operation, work ->
            if (operation == GraphOperation.PREPARATION) total.addAndGet(work.counts().run { computed + cleaned + dirtied + walked + read })
        }
    val catalog = nodeCatalog(parentRelation(RelationDeletePolicy.CASCADE, OWNERSHIP_FAMILY))
    viewStore(catalog.lease(), seed, recorder = recorder).use { views ->
        views.capture().use { lease ->
            val session = AuthoringPlanningSession(lease.root, invocationId = "staging")
            owned.forEachIndexed { index, child ->
                session.deleteAll(listOf(child))
                if (commitBetween) {
                    views.install(views.prepare(AuthoringViewDelta(upsertedResources = mapOf(other to node(label = "edit $index")))))
                }
            }
        }
    }
    return total.get()
}

package com.typewritermc.realm.edit

import com.typewritermc.realm.testing.CommitCost
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.link
import com.typewritermc.realm.testing.measuredCommit
import com.typewritermc.realm.testing.startMeasuring
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId
import java.lang.management.ManagementFactory
import javax.management.ObjectName

/** What a realm of a chain of [size] resources cost: the heap it keeps once started and checked, and its edits. */
data class ChainCosts(
    val size: Int,
    /** The live heap the realm added, from before it was built until its first check pass settled. */
    val retainedBytes: Long,
    /** Label edits in the middle of the chain. */
    val labelEdits: List<CommitCost>,
    /** Resources added under the chain's root, the member that links to none, so the root is their one ancestor. */
    val addedUnderRoot: List<CommitCost>,
    /**
     * Resources added under the chain's leaf, the member none links to, so every member of the chain is an ancestor of
     * theirs, as a new child tag is added under the deepest tag of a hierarchy.
     */
    val addedUnderLeaf: List<CommitCost>,
)

/**
 * [size] resources, each linking to the next through an acyclic relation, the last linking to none: the first is the
 * chain's leaf, the last its root, as a child tag links to its parent.
 */
internal fun chainOf(size: Int): Pair<List<ResourceId>, Map<ResourceId, AuthoringRecord>> {
    val chain = (0 until size).map { ResourceId(value = "chain_$it") }
    val seed =
        chain.withIndex().associate { (index, id) ->
            id to node(first = chain.getOrNull(index + 1)?.let { link(PAIR_FIRST, it) } ?: DataValue.UNFILLED)
        }
    return chain to seed
}

/** The catalog of [chainOf]: node records whose `first` link is acyclic. */
internal fun chainCatalog() = nodeCatalog(pairRelation(families = ACYCLIC_FAMILY))

/**
 * Builds a realm of a chain of [size] resources, settles its checks, and measures the live heap it keeps, then label
 * edits and added links. It returns numbers only, so once it returns nothing keeps the realm alive and the next
 * measurement's baseline holds none of it. Prints its costs.
 */
suspend fun measureChain(size: Int): ChainCosts {
    val (chain, seed) = chainOf(size)
    val baseline = liveHeapBytes()
    return RealmFixture.of(chainCatalog(), seed).use { realm ->
        println("chain of $size: ${realm.startMeasuring()}")
        val retained = liveHeapBytes() - baseline
        val labelEdits =
            (0 until RUNS).map { run ->
                realm
                    .measuredCommit(
                        "chain of $size label edit",
                        EditIntent.createSetValue(at = at(chain[size / 2], "label"), value = DataValue.StringValueWrapper("edit $run")),
                    ).also(::println)
            }

        suspend fun addedUnder(
            parent: ResourceId,
            where: String,
        ) = (0 until RUNS).map { run ->
            realm
                .measuredCommit(
                    "chain of $size added under its $where",
                    EditIntent.createCreateResource(
                        id = ResourceId(value = "${where}_child_$run"),
                        record = node(first = link(PAIR_FIRST, parent)),
                    ),
                ).also(::println)
        }
        val addedUnderRoot = addedUnder(chain.last(), "root")
        val addedUnderLeaf = addedUnder(chain.first(), "leaf")
        ChainCosts(size, retained, labelEdits, addedUnderRoot, addedUnderLeaf).also { println("chain of $size retained $retained bytes") }
    }
}

/** The live heap in bytes after a full collection: the total of a class histogram, which collects first. */
private fun liveHeapBytes(): Long {
    val histogram =
        ManagementFactory.getPlatformMBeanServer().invoke(
            ObjectName("com.sun.management:type=DiagnosticCommand"),
            "gcClassHistogram",
            arrayOf<Any>(emptyArray<String>()),
            arrayOf(Array<String>::class.java.name),
        ) as String
    val total = histogram.lineSequence().first { it.trimStart().startsWith("Total") }
    return total.trim().split(Regex("\\s+"))[2].toLong()
}

/** How many edits of each kind a chain measurement makes; the gates read their median. */
private const val RUNS = 5

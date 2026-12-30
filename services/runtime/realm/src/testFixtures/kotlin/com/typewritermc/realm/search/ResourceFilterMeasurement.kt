package com.typewritermc.realm.search

import com.typewritermc.realm.edit.ACYCLIC_FAMILY
import com.typewritermc.realm.edit.MANY_FIRST
import com.typewritermc.realm.edit.NODE
import com.typewritermc.realm.edit.linkItems
import com.typewritermc.realm.edit.manyRelation
import com.typewritermc.realm.edit.node
import com.typewritermc.realm.edit.nodeCatalog
import com.typewritermc.realm.operation.WorkingObservation
import com.typewritermc.realm.operation.operationObservation
import com.typewritermc.realm.testing.RealmFixture
import skirout.editor.v1.collection.ResourceFilter
import skirout.editor.v1.collection.ResourceLinkFilter
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.random.Random
import kotlin.time.Duration
import kotlin.time.measureTimedValue

/** One read, run once for each of [took]: every different range and total it gave, and those a full scan gives. */
internal data class ResourceFilterMeasurement(
    val label: String,
    val expected: Pair<List<String>, Int>,
    val answers: Set<Pair<List<String>, Int>>,
    val took: List<Duration>,
) {
    override fun toString(): String =
        "$label: ${expected.second} found, first ${took.first()}, median ${took.sorted()[took.size / 2]} of ${took.size}, slowest ${took.max()}"
}

/**
 * Reads a range of a realm of [size] resources without a filter and with the filter of a shelf: two included tags with
 * the tags below them and one excluded. The realm has 200 tags, seven below each other tag, and everything else has one
 * to three tags. The same reads run on the saved view and on one with an unsaved edit, which every request makes anew.
 * Prints each read.
 */
internal suspend fun measureFilteredReads(size: Int): List<ResourceFilterMeasurement> {
    val random = Random(164)
    val parents = (1 until TAGS).associate { tag(it) to setOf(tag((it - 1) / BRANCHES)) }
    val tagged = (0 until size - TAGS).associate { "item-$it" to List(random.nextInt(1, 4)) { tag(random.nextInt(TAGS)) }.toSet() }
    val links = mapOf(tag(0) to emptySet<String>()) + parents + tagged
    val retagged = mapOf("item-0" to setOf(tag(1)))

    return RealmFixture.of(nodeCatalog(manyRelation(families = ACYCLIC_FAMILY)), links.records()).use { realm ->
        realm.views.capture().use { lease ->
            listOf(null to "no filter", SHELF to "the filter of a shelf").flatMap { (filter, name) ->
                listOf(emptyMap<String, Set<String>>() to "", retagged to " with an unsaved edit").map { (edited, state) ->
                    val held = links + edited
                    val expected = held.keys.filter { filter == null || onShelf(it, held) }.sorted()
                    val answers = linkedSetOf<Pair<List<String>, Int>>()
                    val took =
                        List(RUNS) {
                            measureTimedValue {
                                val view =
                                    if (edited.isEmpty()) {
                                        lease.root
                                    } else {
                                        lease.operationObservation(WorkingObservation(lease.root.observationId, edited.records()))
                                    }
                                view.searchResources(ResourceSearch(among = filter?.let { view.resourcesMatching(it) }, limit = RANGE))
                            }.let { (range, time) ->
                                answers += range.hits.map { it.resource.value } to range.total
                                time
                            }
                        }
                    ResourceFilterMeasurement(
                        label = "$size resources, $name$state",
                        expected = expected.take(RANGE) to expected.size,
                        answers = answers,
                        took = took,
                    ).also(::println)
                }
            }
        }
    }
}

private const val TAGS = 200
private const val BRANCHES = 7
private const val RUNS = 9
private const val RANGE = 100

private const val FIRST_INCLUDED = 1
private const val SECOND_INCLUDED = 2
private const val EXCLUDED = 9

private fun tag(index: Int) = "tag-$index"

private fun Map<String, Set<String>>.records(): Map<ResourceId, AuthoringRecord> =
    entries.associate { (id, targets) ->
        ResourceId(value = id) to node(manyFirst = linkItems(MANY_FIRST, *targets.map { ResourceId(value = it) }.toTypedArray()))
    }

private val SHELF: ResourceFilter =
    ResourceFilter.AllWrapper(
        listOf(
            ResourceFilter.TypeWrapper(NODE),
            ResourceFilter.AnyWrapper(listOf(tagged(FIRST_INCLUDED), tagged(SECOND_INCLUDED))),
            ResourceFilter.createNot(filter = tagged(EXCLUDED)),
        ),
    )

private fun tagged(index: Int) =
    ResourceFilter.LinksWrapper(
        ResourceLinkFilter(ends = listOf(MANY_FIRST), target = ResourceId(value = tag(index)), through = listOf(MANY_FIRST)),
    )

/** Whether [id] belongs on the shelf, found by climbing from it over [links] instead of following the filter. */
private fun onShelf(
    id: String,
    links: Map<String, Set<String>>,
): Boolean {
    val above = links.getValue(id).toMutableSet()
    do {
        val climbed = above.addAll(above.flatMap { links.getValue(it) })
    } while (climbed)
    return (tag(FIRST_INCLUDED) in above || tag(SECOND_INCLUDED) in above) && tag(EXCLUDED) !in above
}

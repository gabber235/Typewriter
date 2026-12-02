package com.typewritermc.realm.operation

import com.typewritermc.realm.authoring.AuthoringLease
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.authoring.TEST_DEFINITIONS
import com.typewritermc.realm.edit.PAIR_FIRST
import com.typewritermc.realm.edit.PAIR_SECOND
import com.typewritermc.realm.edit.link
import com.typewritermc.realm.edit.node
import com.typewritermc.realm.edit.nodeCatalog
import com.typewritermc.realm.edit.pairRelation
import com.typewritermc.realm.edit.path
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.graphWorkOf
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The reason a Realm on [catalog] holding [seed] refuses an operation overlay that upserts [upserts] and removes
 * [removals], as the observation of the saved state reports it, or null when it accepts the overlay.
 */
internal suspend fun overlayRefusal(
    seed: Map<ResourceId, AuthoringRecord>,
    upserts: Map<ResourceId, AuthoringRecord> = emptyMap(),
    removals: Set<ResourceId> = emptySet(),
    catalog: DefinitionCatalog = DefinitionCatalog(TEST_DEFINITIONS),
): String? =
    RealmFixture.of(catalog, seed).use { realm ->
        realm.views.capture().use { lease: AuthoringLease ->
            try {
                lease.operationObservation(WorkingObservation(lease.root.observationId, upserts, removals))
                null
            } catch (refused: IllegalArgumentException) {
                refused.message
            }
        }
    }

/**
 * The graph steps judging an overlay that adds one linked pair takes, on a Realm holding [pairs] linked pairs of the
 * pair relation. An overlay judged before it settles what any overlay reads on the live graph, so the count is the
 * second overlay's own.
 */
internal suspend fun overlayJudgeWork(pairs: Int): Long {
    fun pair(name: String): Map<ResourceId, AuthoringRecord> {
        val first = ResourceId(value = "$name-first")
        val second = ResourceId(value = "$name-second")
        return mapOf(
            first to node(first = link(PAIR_FIRST, second, path("second"))),
            second to node(second = link(PAIR_SECOND, first, path("first"))),
        )
    }
    val seed = (0 until pairs).fold(emptyMap<ResourceId, AuthoringRecord>()) { all, it -> all + pair("p$it") }
    return RealmFixture.of(nodeCatalog(pairRelation()), seed).use { realm ->
        fun judge(name: String) =
            realm.views.capture().use { lease: AuthoringLease ->
                lease.operationObservation(WorkingObservation(lease.root.observationId, pair(name))).catalog.close()
            }
        realm.graphWorkOf(GraphOperation.OVERLAY_JUDGE) { judge("warm") }
        realm.graphWorkOf(GraphOperation.OVERLAY_JUDGE) { judge("added") }
    }
}

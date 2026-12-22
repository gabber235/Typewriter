package com.typewritermc.realm.edit

import com.typewritermc.formula.values.OwnerChain
import com.typewritermc.realm.authoring.evidenceNow
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.formula.StructureOf
import com.typewritermc.realm.testing.Blocker
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.blockers
import com.typewritermc.realm.testing.grewFrom
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.subject
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.checking.FindingStatus
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.kernel.v1.resource_id.ResourceId

val StructureFindingsTest by testSuite {
    val first = ResourceId(value = "first")

    val second = ResourceId(value = "second")

    val target = ResourceId(value = "target")

    val ownership = nodeCatalog(pairRelation(families = OWNERSHIP_FAMILY))

    listOf(
        Triple(
            "an owned resource with two owners",
            ownership to
                mapOf(first to node(first = link(PAIR_FIRST, target)), second to node(first = link(PAIR_FIRST, target)), target to node()),
            Blocker(target.value, "multiple_immediate_owners"),
        ),
        Triple("an ownable resource without an owner", ownership to mapOf(first to node()), Blocker(first.value, "owner_required")),
        Triple(
            "a cycle through an acyclic relation",
            nodeCatalog(pairRelation(families = ACYCLIC_FAMILY)) to
                mapOf(first to node(first = link(PAIR_FIRST, second)), second to node(first = link(PAIR_FIRST, first))),
            Blocker(first.value, "relation_cycle"),
        ),
        Triple(
            "two links into an end that holds one",
            nodeCatalog(pairRelation()) to
                mapOf(first to node(first = link(PAIR_FIRST, target)), second to node(first = link(PAIR_FIRST, target)), target to node()),
            Blocker(target.value, "first_endpoint_cardinality_exceeded"),
        ),
        Triple(
            "two links out of an end that holds one",
            nodeCatalog(pairRelation()) to
                mapOf(
                    first to node(),
                    second to node(second = link(PAIR_SECOND, first)),
                    target to node(second = link(PAIR_SECOND, first)),
                ),
            Blocker(first.value, "second_endpoint_cardinality_exceeded"),
        ),
    ).forEach { (rule, stored, expected) ->
        test("$rule stored before the realm starts blocks publishing") {
            RealmFixture.of(stored.first, stored.second).use { realm -> realm.blockers() shouldContain expected }
        }
    }

    test("a catalog that turns a relation into ownership makes a resource linked from two sources a two owner finding") {
        val linked = { id: String -> ListItem(id = ItemId(value = id), value = link(MANY_FIRST, target)) }
        val seed = mapOf(first to node(manyFirst = listOf(linked("a"))), second to node(manyFirst = listOf(linked("b"))), target to node())
        RealmFixture.of(nodeCatalog(manyRelation()), seed).use { realm ->
            realm.blockers() shouldNotContain Blocker(target.value, "multiple_immediate_owners")

            realm.restart(nodeCatalog(manyRelation(families = OWNERSHIP_FAMILY)))

            realm.blockers() shouldContain Blocker(target.value, "multiple_immediate_owners")
        }
    }

    test("the owner climb scopes use stops at a resource with two owners instead of picking one") {
        val seed =
            mapOf(
                first to node(first = link(PAIR_FIRST, target)),
                second to node(first = link(PAIR_FIRST, target)),
                target to node(),
            )
        RealmFixture.of(ownership, seed).use { realm ->
            realm.readNow(OwnerChain(target)) shouldBe emptyList()
        }
    }

    test("the owner climb scopes use ends on an ownership loop") {
        val seed = mapOf(first to node(first = link(PAIR_FIRST, second)), second to node(first = link(PAIR_FIRST, first)))
        RealmFixture.of(nodeCatalog(pairRelation(families = OWNERSHIP_FAMILY + ACYCLIC_FAMILY)), seed).use { realm ->
            realm.readNow(OwnerChain(first)) shouldBe listOf(second)
        }
    }

    test("a resource on a cycle through another resource that links to itself is on a cycle too, whichever link comes first") {
        val linked = { id: String, to: ResourceId -> ListItem(id = ItemId(value = id), value = link(MANY_FIRST, to)) }
        listOf(listOf(linked("self", first), linked("on", second)), listOf(linked("on", second), linked("self", first))).forEach { links ->
            val seed = mapOf(first to node(manyFirst = links), second to node(manyFirst = listOf(linked("back", first))))
            RealmFixture.of(nodeCatalog(manyRelation(families = ACYCLIC_FAMILY)), seed).use { realm ->
                realm.blockers().filter { it.code == "relation_cycle" }.mapTo(hashSetOf()) { it.resource } shouldBe
                    setOf(first.value, second.value)
            }
        }
    }

    test("a resource's structure evidence holds one cycle answer instead of the links above it") {
        val acyclic = pairRelation(families = ACYCLIC_FAMILY)
        val chain = (0 until 50).map { ResourceId(value = "chain_$it") }
        val seed =
            chain.withIndex().associate { (index, id) ->
                id to
                    node(first = chain.getOrNull(index + 1)?.let { link(PAIR_FIRST, it) } ?: DataValue.UNFILLED)
            }
        RealmFixture.of(nodeCatalog(acyclic), seed).use { realm ->
            val evidence = realm.evidenceNow(StructureOf(chain.last()))

            evidence.mapNotNullTo(hashSetOf()) { it.subject } shouldBe setOf(chain.last())
            evidence.filterIsInstance<CheckEvidence.CycleWrapper>().map { it.value } shouldBe
                listOf(CheckEvidence.Cycle(resource = chain.last(), relation = acyclic.id, expected = false))
        }
    }

    test("a link added above a long acyclic chain reruns the cycle check only at its two ends") {
        val chain = (0 until 1_000).map { ResourceId(value = "chain_$it") }
        val seed =
            chain.withIndex().associate { (index, id) ->
                id to
                    node(first = chain.getOrNull(index + 1)?.let { link(PAIR_FIRST, it) } ?: DataValue.UNFILLED)
            }
        RealmFixture.of(nodeCatalog(pairRelation(families = ACYCLIC_FAMILY)), seed, countsRuns = true).use { realm ->
            realm.settle()
            val before = realm.graphRuns.cycleChecks()

            realm
                .commit(
                    EditIntent.createCreateResource(id = target, record = node(first = link(PAIR_FIRST, chain.first()))),
                ).shouldBeCommitted()
            realm.settle()

            realm.graphRuns.cycleChecks().grewFrom(before) shouldBe setOf(chain.first(), target)
        }
    }

    test("an edit away from a cycle reruns none of its cycle checks") {
        val bystander = ResourceId(value = "bystander")
        val seed =
            mapOf(
                first to node(first = link(PAIR_FIRST, second)),
                second to node(first = link(PAIR_FIRST, target)),
                target to node(first = link(PAIR_FIRST, first)),
                bystander to node(),
            )
        RealmFixture.of(nodeCatalog(pairRelation(families = ACYCLIC_FAMILY)), seed, countsRuns = true).use { realm ->
            realm.settle()
            val before = realm.graphRuns.cycleChecks()

            realm
                .commit(
                    EditIntent.createSetValue(at = at(bystander, "label"), value = DataValue.StringValueWrapper("moved")),
                ).shouldBeCommitted()
            realm.settle()

            realm.graphRuns.cycleChecks().grewFrom(before) shouldBe emptySet()
        }
    }

    test("breaking a cycle far from a member marks that member's cycle finding outdated in the reply") {
        val seed =
            mapOf(
                first to node(first = link(PAIR_FIRST, second)),
                second to node(first = link(PAIR_FIRST, target)),
                target to node(first = link(PAIR_FIRST, first)),
            )
        RealmFixture.of(nodeCatalog(pairRelation(families = ACYCLIC_FAMILY)), seed).use { realm ->
            realm.blockers() shouldContain Blocker(target.value, "relation_cycle")

            val reply = realm.commit(EditIntent.createSetValue(at = at(first, "first"), value = DataValue.UNFILLED)).shouldBeCommitted()

            reply.findings
                .filter { set -> set.status == FindingStatus.CURRENT && set.ticket.instance.location.resource == target }
                .flatMap { it.findings }
                .map { it.code } shouldNotContain "relation_cycle"
        }
    }
}

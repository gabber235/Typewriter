package com.typewritermc.realm.edit

import com.typewritermc.authoring.edit.expectations
import com.typewritermc.authoring.of
import com.typewritermc.operations.Cloneability
import com.typewritermc.realm.edit.PreparedOperationCase.LinkChange
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toResourceIds
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.catalog.RelationDeletePolicy
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

val PreparedOperationLinksTest by testSuite {
    val owning = nodeCatalog(parentRelation(RelationDeletePolicy.CASCADE, OWNERSHIP_FAMILY), holdingRelation(OWNERSHIP_FAMILY))
    val subject = ResourceId(value = "subject")
    val owner = ResourceId(value = "owner")
    val destination = ResourceId(value = "destination")
    val layout = ResourceId(value = "layout")
    val holder = ResourceId(value = "holder")
    val member = ResourceId(value = "member")
    val loose = ResourceId(value = "loose")
    val kept = ResourceId(value = "kept")
    val target = ResourceId(value = "target")
    val passer = ResourceId(value = "passer")
    val onward = ResourceId(value = "onward")
    val back = ResourceId(value = "back")

    val subjectGainsHolder =
        LinkChange(
            "the resource gains a holder",
            EditIntent.createSetValue(at = at(holder, "held"), value = linkList(HOLDING_FIRST, subject)),
        )
    val subjectGainsMember =
        LinkChange(
            "the resource gains a held member",
            EditIntent.createSetValue(at = at(member, "holder"), value = link(HOLDING_SECOND, subject)),
        )
    val alone = mapOf(subject to node(label = "subject"), holder to holder(), member to holder())
    val owned =
        mapOf(
            owner to node(children = childItems(subject)),
            subject to node(parent = ownedBy(owner, subject)),
            holder to holder(),
            member to holder(),
        )
    val moving = owned + mapOf(destination to node(), layout to layoutNode(), loose to node(), kept to holder())

    val cases =
        listOf(
            PreparedOperationCase(
                operation = "duplicating a resource",
                catalog = owning,
                seed = alone,
                subjects = listOf(subject),
                reliedOn = listOf(subjectGainsMember, subjectGainsHolder),
            ) { duplicate(listOf(subject).toResourceIds()) },
            PreparedOperationCase(
                operation = "asking whether a resource can be duplicated",
                catalog = owning,
                seed = alone,
                subjects = listOf(subject),
                reliedOn = listOf(subjectGainsMember),
                farEnd = subjectGainsHolder,
            ) {
                check(cloneabilityOf(listOf(subject).toResourceIds()) == Cloneability.Allowed)
                checkedSet(at(subject, "label"), DataValue.StringValueWrapper("copyable"))
            },
            PreparedOperationCase(
                operation = "asking a resource's owner",
                catalog = owning,
                seed = owned,
                subjects = listOf(subject),
                reliedOn = listOf(subjectGainsHolder),
                farEnd = subjectGainsMember,
            ) {
                check(ownerOf(subject.toResourceId()) == owner.toResourceId())
                checkedSet(at(owner, "label"), DataValue.StringValueWrapper("the owner"))
            },
            PreparedOperationCase(
                operation = "moving a resource to another owner",
                catalog = owning,
                seed = moving,
                subjects = listOf(subject),
                reliedOn = listOf(subjectGainsHolder),
                farEnd = subjectGainsMember,
            ) { move(listOf(subject).toResourceIds(), destination.toResourceId(), null) },
            PreparedOperationCase(
                operation = "moving a resource onto a graph layout",
                catalog = owning,
                seed = moving,
                subjects = listOf(subject),
                reliedOn = listOf(subjectGainsHolder),
                farEnd = subjectGainsMember,
            ) { move(listOf(subject).toResourceIds(), layout.toResourceId(), null) },
            PreparedOperationCase(
                operation = "placing a moved resource among a graph layout's members",
                catalog = owning,
                seed = moving,
                subjects = listOf(subject),
                reliedOn =
                    listOf(
                        LinkChange(
                            "the layout gains a held member",
                            EditIntent.createSetValue(at = at(layout, "held"), value = linkList(HOLDING_FIRST, loose)),
                        ),
                    ),
                farEnd =
                    LinkChange(
                        "the layout gains a holder",
                        EditIntent.createSetValue(at = at(holder, "held"), value = linkList(HOLDING_FIRST, layout)),
                    ),
            ) { move(listOf(subject).toResourceIds(), layout.toResourceId(), null) },
            PreparedOperationCase(
                operation = "moving a resource into an owner another author adds a member to",
                catalog = owning,
                seed = moving,
                subjects = listOf(subject),
                reliedOn = emptyList(),
                farEnd =
                    LinkChange(
                        "another author adds a member to the same owner",
                        EditIntent.createInsert(
                            at = at(destination, "children"),
                            after = null,
                            item = linkItems(PARENT_FIRST, kept).single(),
                        ),
                    ),
            ) { move(listOf(subject).toResourceIds(), destination.toResourceId(), null) },
            PreparedOperationCase(
                operation = "moving a resource while it gains a link of an unrelated relation",
                catalog =
                    nodeCatalog(
                        parentRelation(RelationDeletePolicy.CASCADE, OWNERSHIP_FAMILY),
                        holdingRelation(OWNERSHIP_FAMILY),
                        manyRelation(),
                    ),
                seed = moving,
                subjects = listOf(subject),
                reliedOn = emptyList(),
                farEnd =
                    LinkChange(
                        "the resource gains a link of an unrelated relation",
                        EditIntent.createSetValue(at = at(subject, "manyFirst"), value = linkList(MANY_FIRST, kept)),
                    ),
            ) { move(listOf(subject).toResourceIds(), destination.toResourceId(), null) },
            PreparedOperationCase(
                operation = "deleting a resource",
                catalog = owning,
                seed = moving,
                subjects = listOf(holder),
                reliedOn =
                    listOf(
                        // The child names its owner in its own field, so the owner's record stays as it was.
                        LinkChange(
                            "another author links a new owned child under it from the child",
                            EditIntent.createSetValue(at = at(loose, "parent"), value = link(PARENT_SECOND, holder)),
                        ),
                    ),
            ) { delete(listOf(holder).toResourceIds()) },
            PreparedOperationCase(
                operation = "linking a resource to a target in an acyclic relation",
                catalog = nodeCatalog(manyRelation(families = ACYCLIC_FAMILY)),
                seed =
                    mapOf(
                        subject to node(),
                        target to node(manyFirst = linkItems(MANY_FIRST, passer)),
                        passer to holder(),
                        onward to node(),
                        back to node(),
                    ),
                subjects = listOf(subject),
                reliedOn =
                    listOf(
                        LinkChange(
                            "a resource the target links to links onward",
                            EditIntent.createSetValue(at = at(onward, "manySecond"), value = linkList(MANY_SECOND, passer)),
                        ),
                    ),
                farEnd =
                    LinkChange(
                        "another resource links to a resource the target links to",
                        EditIntent.createSetValue(at = at(back, "manyFirst"), value = linkList(MANY_FIRST, passer)),
                    ),
            ) { link(listOf(subject).toResourceIds(), target.toResourceId()) },
        )

    cases.forEach { case ->
        case.reliedOn.forEach { change ->
            test("${case.operation}: when ${change.name} before the confirm, the confirm is refused and changes nothing") {
                val confirm = case.confirmAfter(change)

                confirm.response.shouldBeInstanceOf<CommitPreparedEditResponse.ConflictErrorWrapper>()
                confirm.after shouldBe confirm.before
            }
        }
        case.farEnd?.let { far ->
            test("${case.operation}: when ${far.name} before the confirm, the confirm still commits") {
                case.confirmAfter(far).response.shouldBeCommitted()
            }
        }
    }

    // Whether a copy can keep an outside link follows the slot the outside resource's type gives the link's other end.
    test("asking whether a resource can be duplicated relies on the type of each outside resource it links to") {
        val seed = mapOf(subject to node(first = link(PAIR_FIRST, holder)), holder to holder())
        RealmFixture.of(nodeCatalog(pairRelation()), seed).use { realm ->
            val prepared =
                realm.asUser("author").operate(listOf(subject)) {
                    check(cloneabilityOf(listOf(subject).toResourceIds()) == Cloneability.Allowed)
                    checkedSet(at(subject, "label"), DataValue.StringValueWrapper("copyable"))
                }

            prepared.expectations shouldContainAll
                listOf(
                    EditExpectation.createExists(at = ValueLocation.of(holder), expected = true),
                    EditExpectation.createConfiguration(at = ValueLocation.of(holder), expected = holder().configuration),
                )
        }
    }
}

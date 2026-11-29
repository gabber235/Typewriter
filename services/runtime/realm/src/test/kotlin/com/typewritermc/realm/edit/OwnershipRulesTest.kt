package com.typewritermc.realm.edit

import com.typewritermc.authoring.RealmRootDefinition
import com.typewritermc.realm.testing.Blocker
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.blockers
import com.typewritermc.realm.testing.completeRecord
import com.typewritermc.realm.testing.link
import com.typewritermc.realm.testing.linkValue
import com.typewritermc.realm.testing.links
import com.typewritermc.realm.testing.operationPreparation
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.types.RESOURCE_OWNERSHIP_FAMILY_ID
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.namedUse
import com.typewritermc.types.of
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toResourceIds
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import skirout.editor.v1.catalog.EndpointCardinality
import skirout.editor.v1.catalog.EndpointDefinition
import skirout.editor.v1.catalog.EndpointSlot
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.catalog.RelationDeletePolicy
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RelationFamilyId
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ResourceMatchTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Ownership over a catalog whose members are held only by their owner's collection, like keyframes in a segment. They
 * have no inverse field to relink, so their owner candidates and moves go through the owners' own bindings. A member
 * that does have an inverse field has the owner that field names; a collection that lists it while the field names
 * another owner holds a broken link, not a second owner.
 */
val OwnershipRulesTest by testSuite {
    val first = ResourceId(value = "first")

    val second = ResourceId(value = "second")

    val keyframe = ResourceId(value = "keyframe")

    val other = ResourceId(value = "other")

    val root = ResourceId(value = "root")

    val ownerType = TypeDefinitionId.qualified("owner_side", "segment")

    val memberType = TypeDefinitionId.qualified("owner_side", "keyframe")

    val childLink = TypeDefinitionId.qualified("owner_side", "keyframe_link")

    val childrenType = TypeDefinitionId.qualified("owner_side", "keyframes")

    val childLinkUse = childLink.namedUse()

    val childrenUse = childrenType.namedUse()

    val ownership = RelationId(value = "segment_keyframes")

    val ownerEndpoint = EndpointId(value = "segment_keyframes:first")

    val memberEndpoint = EndpointId(value = "segment_keyframes:second")

    val ownershipContract =
        RelationContract.of(
            ownership,
            EndpointDefinition(
                id = ownerEndpoint,
                slot = EndpointSlot.FIRST,
                resource = ResourceMatchTemplate.TypeWrapper(ownerType.template()),
                cardinality = EndpointCardinality.ONE,
                onDelete = RelationDeletePolicy.CASCADE,
            ),
            EndpointDefinition(
                id = memberEndpoint,
                slot = EndpointSlot.SECOND,
                resource = ResourceMatchTemplate.TypeWrapper(memberType.template()),
                cardinality = EndpointCardinality.MANY,
                onDelete = RelationDeletePolicy.CLEAR,
            ),
            setOf(RelationFamilyId(value = RESOURCE_OWNERSHIP_FAMILY_ID)),
        )

    val definitions =
        listOf(
            TypeDefinition.partial(
                id = ownerType,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = ownerType, name = "children"),
                                    type = childrenType.template(),
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            ),
            TypeDefinition.partial(
                id = memberType,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = memberType, name = "frame"),
                                    type = ScalarKind.TEXT.template,
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
            ),
            TypeDefinition.partial(
                id = RealmRootDefinition.id,
                representation =
                    RepresentationTemplate.createRecord(
                        fields =
                            listOf(
                                FieldDeclaration.partial(
                                    owner = FieldOwner(definition = RealmRootDefinition.id, name = "frame"),
                                    type = ScalarKind.TEXT.template,
                                    overrides = listOf(FieldOwner(definition = memberType, name = "frame")),
                                ),
                            ),
                        form = RecordForm.CONCRETE,
                    ),
                parents = listOf(memberType.namedTemplate()),
            ),
            TypeDefinition.partial(
                id = childLink,
                representation =
                    RepresentationTemplate.createLink(
                        endpoint = ownerEndpoint,
                        target = ResourceMatchTemplate.TypeWrapper(memberType.template()),
                    ),
            ),
            TypeDefinition.partial(
                id = childrenType,
                representation = RepresentationTemplate.createSequence(item = childLink.template(), kind = CollectionKind.LIST),
            ),
        )

    val ownerSide = DefinitionCatalog(definitions, listOf(ownershipContract))

    /** Two segments, the first holding both keyframes, and the realm root, whose type is a keyframe's subtype. */
    val seed =
        mapOf(
            root to completeRecord(RealmRootDefinition.id, "frame" to DataValue.StringValueWrapper("0")),
            first to
                completeRecord(
                    ownerType,
                    "children" to
                        DataValue.named(
                            childrenUse,
                            DataValue.listValue(
                                listOf(
                                    ListItem(id = ItemId(value = "child_0"), value = linkValue(childLinkUse, ownerEndpoint, keyframe)),
                                    ListItem(id = ItemId(value = "child_1"), value = linkValue(childLinkUse, ownerEndpoint, other)),
                                ),
                            ),
                        ),
                ),
            second to completeRecord(ownerType, "children" to DataValue.named(childrenUse, DataValue.listValue(emptyList()))),
            keyframe to completeRecord(memberType, "frame" to DataValue.StringValueWrapper("0")),
            other to completeRecord(memberType, "frame" to DataValue.StringValueWrapper("0")),
        )

    test("a member without a back reference lists every owner whose collection accepts it") {
        RealmFixture.of(ownerSide, seed).use { realm ->
            realm
                .commit {
                    operationPreparation(listOf(keyframe, other), name = "owner-side")
                        .ownerCandidatesOf(keyframe.toResourceId())
                        .toList() shouldBe listOf(first, second).toResourceIds()
                }.shouldBeCommitted()
        }
    }

    test("moving members without a back reference releases them from the old owner and reads current owners") {
        RealmFixture.of(ownerSide, seed).use { realm ->
            realm
                .commit {
                    val preparation = operationPreparation(listOf(keyframe, other), name = "owner-side")
                    preparation.move(listOf(keyframe.toResourceId()), second.toResourceId(), null)
                    preparation.ownerOf(keyframe.toResourceId()) shouldBe second.toResourceId()
                    preparation.move(listOf(other.toResourceId()), second.toResourceId(), null)
                    preparation.ownerOf(other.toResourceId()) shouldBe second.toResourceId()
                }.shouldBeCommitted()

            realm.resources.getValue(first).links("children") shouldBe emptyList()
            realm.resources.getValue(second).links("children") shouldBe listOf(keyframe, other)
        }
    }

    test("a member held by two owners reads as unowned: no owner to move to, and a move from either is refused") {
        val heldTwice =
            seed +
                (
                    second to
                        completeRecord(
                            ownerType,
                            "children" to
                                DataValue.named(
                                    childrenUse,
                                    DataValue.listValue(
                                        listOf(
                                            ListItem(
                                                id = ItemId(value = "child_2"),
                                                value = linkValue(childLinkUse, ownerEndpoint, keyframe),
                                            ),
                                        ),
                                    ),
                                ),
                        )
                )
        RealmFixture.of(ownerSide, heldTwice).use { realm ->
            realm
                .commit {
                    val preparation = operationPreparation(listOf(keyframe), name = "owner-side")
                    preparation.ownerOf(keyframe.toResourceId()) shouldBe null
                    preparation.ownerCandidatesOf(keyframe.toResourceId()).toList() shouldBe emptyList()
                    shouldThrow<IllegalArgumentException> { preparation.move(listOf(keyframe.toResourceId()), first.toResourceId(), null) }
                        .message shouldBe "The resource has more than one owner; remove all but one before moving it."
                }

            realm.resources.getValue(first).links("children") shouldBe listOf(keyframe, other)
            realm.resources.getValue(second).links("children") shouldBe listOf(keyframe)
        }
    }

    test("the realm root is not reported as needing an owner even when its type could be owned, while a loose member is") {
        val loose = ResourceId(value = "loose")
        val looseRecord = completeRecord(memberType, "frame" to DataValue.StringValueWrapper("0"))
        RealmFixture.of(ownerSide, seed + (loose to looseRecord)).use { realm ->
            val blockers = realm.blockers()

            blockers shouldContain Blocker(loose.value, "owner_required")
            blockers shouldNotContain Blocker(root.value, "owner_required")
        }
    }

    test("a member whose own parent field names another owner than the collection listing it has that one owner everywhere") {
        val child = ResourceId(value = "child")
        val seed =
            mapOf(
                first to node(children = childItems(child)),
                second to node(),
                child to node(parent = link(PARENT_SECOND, second)),
            )
        RealmFixture.of(nodeCatalog(parentRelation(families = OWNERSHIP_FAMILY)), seed).use { realm ->
            realm.blockers().filter { it.resource == child.value }.map { it.code } shouldNotContain "multiple_immediate_owners"
            realm
                .commit {
                    val preparation = operationPreparation(listOf(child), name = "mixed")
                    preparation.ownerOf(child.toResourceId()) shouldBe second.toResourceId()
                    // Moving it onto the owner it already has changes nothing.
                    preparation.move(listOf(child.toResourceId()), second.toResourceId(), null)
                }.shouldBeCommitted()

            realm.resources.getValue(child).link("parent") shouldBe second
            realm.resources.getValue(second).links("children") shouldBe emptyList()
        }
    }
}

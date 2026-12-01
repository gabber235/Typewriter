package com.typewritermc.realm.edit

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.codes
import com.typewritermc.realm.testing.fieldKey
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.linkValue
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.textUse
import com.typewritermc.testkit.definitions
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.namedUse
import com.typewritermc.types.of
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.catalog.EndpointCardinality
import skirout.editor.v1.catalog.EndpointDefinition
import skirout.editor.v1.catalog.EndpointSlot
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.catalog.RelationDeletePolicy
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ResourceMatchTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeParameter
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/*
 * A link whose target stops being of its endpoint's type through a third resource. The relation's second end takes a
 * box<text>; the target is a box of whatever type the declarer's field holds. Changing that field to another type breaks
 * the link while neither the link's holder nor its target is written.
 */
val RetypedTargetTest by testSuite {
    val box = TypeDefinitionId.qualified("test", "box")
    val holderType = TypeDefinitionId.qualified("test", "typed_holder")
    val declarerType = TypeDefinitionId.qualified("test", "declarer")
    val typedLink = TypeDefinitionId.qualified("test", "typed_link")
    val typed = RelationId(value = "typed")
    val first = EndpointId(value = "typed:first")
    val second = EndpointId(value = "typed:second")
    val holder = ResourceId(value = "holder")
    val other = ResourceId(value = "other")
    val target = ResourceId(value = "target")
    val declarer = ResourceId(value = "declarer")

    val catalog =
        DefinitionCatalog(
            definitions {
                record(box, parameters = listOf(TypeParameter.partial(key = ParameterKey(owner = box, index = 0), name = "T")))
                record(holderType) { field("target", typedLink.template()) }
                record(declarerType) { field("value", ScalarKind.TYPE.template) }
            } +
                // The slot takes any resource, so only the relation's end decides whether the target fits.
                TypeDefinition.partial(
                    id = typedLink,
                    parameters = emptyList(),
                    representation = RepresentationTemplate.createLink(endpoint = first, target = ResourceMatchTemplate.ANY_RESOURCE),
                ),
            listOf(
                RelationContract.of(
                    typed,
                    EndpointDefinition(
                        id = first,
                        slot = EndpointSlot.FIRST,
                        resource = ResourceMatchTemplate.TypeWrapper(holderType.template()),
                        cardinality = EndpointCardinality.ONE,
                        onDelete = RelationDeletePolicy.CLEAR,
                    ),
                    // Deleting a target its links reach is refused, so a delete of the target relies on the links into it.
                    EndpointDefinition(
                        id = second,
                        slot = EndpointSlot.SECOND,
                        resource = ResourceMatchTemplate.TypeWrapper(box.namedTemplate(listOf(ScalarKind.TEXT.template)).template),
                        cardinality = EndpointCardinality.MANY,
                        onDelete = RelationDeletePolicy.RESTRICT,
                    ),
                    emptySet(),
                ),
            ),
        )
    val linkToTarget = linkValue(typedLink.namedUse(), first, target)
    val declared = ValueLocation.of(declarer, ValuePath.root.field("value"))
    val otherTarget = ValueLocation.of(other, ValuePath.root.field("target"))

    fun holderRecord(link: DataValue) = AuthoringRecord.of(TypeSelection.of(holderType.namedUse()), mapOf("target" to link))

    val seed =
        mapOf(
            declarer to AuthoringRecord.of(TypeSelection.of(declarerType.namedUse()), mapOf("value" to DataValue.TypeUseWrapper(textUse))),
            target to AuthoringRecord.of(TypeSelection.of(box, mapOf(0 to fieldKey(declarer))), emptyMap()),
            holder to holderRecord(linkToTarget),
            other to holderRecord(DataValue.UNFILLED),
        )

    fun retypeTo(use: TypeUse) = EditIntent.createSetValue(at = declared, value = DataValue.TypeUseWrapper(use))

    /** The retype as the panel sends set_value: guarded by the place it writes and the value it replaces, nothing else. */
    fun RealmFixture.retypeAsThePanelSends(): PreparedEdit =
        prepare(listOf(retypeTo(intUse))).copy(
            expectations =
                listOf(
                    EditExpectation.createExists(at = ValueLocation.of(declarer), expected = true),
                    EditExpectation.createConfiguration(
                        at = ValueLocation.of(declarer),
                        expected = TypeSelection.of(declarerType.namedUse()),
                    ),
                    EditExpectation.createConfiguration(at = declared, expected = null),
                    EditExpectation.createValue(at = declared, expected = DataValue.TypeUseWrapper(textUse)),
                ),
        )

    test("retyping a link's target through a third resource commits with the panel's guards") {
        RealmFixture.of(catalog, seed).use { realm ->
            realm.commit(realm.retypeAsThePanelSends()).shouldBeCommitted()
        }
    }

    test(
        "a save prepared on a state another author has since overtaken is judged against that state, also where it writes what they wrote",
    ) {
        RealmFixture.of(catalog, seed).use { realm ->
            realm.views.capture().use { loaded ->
                realm.commit(EditIntent.createSetValue(at = otherTarget, value = linkToTarget)).shouldBeCommitted()
                realm.commit(realm.retypeAsThePanelSends()).shouldBeCommitted()

                // The state the author loaded has the target of the relation's type, so the same link is new to it and broken.
                val save =
                    PreparedEdit(
                        catalog = loaded.root.catalog.generation,
                        expectations = emptyList(),
                        intents = listOf(EditIntent.createSetValue(at = otherTarget, value = linkToTarget), retypeTo(intUse)),
                    )
                loaded.root
                    .propose(save, GraphOperation.PREVIEW_JUDGE)
                    .shouldBeInstanceOf<Proposal.Refused>()
                    .problems.codes shouldContain "target_resource_type_mismatch"
            }
        }
    }
}

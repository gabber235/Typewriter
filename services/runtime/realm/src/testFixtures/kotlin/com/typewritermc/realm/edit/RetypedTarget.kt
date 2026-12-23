package com.typewritermc.realm.edit

import com.typewritermc.authoring.edit.expectations
import com.typewritermc.authoring.field
import com.typewritermc.authoring.links
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.realm.authoring.savedState
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.fieldKey
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.linkValue
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.unobserved
import com.typewritermc.testkit.definitions
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.namedUse
import com.typewritermc.types.of
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import skirout.editor.v1.authoring.AdmissionWindow
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.authoring_facts.TraversalDirection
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

/**
 * A link whose target stops being of its endpoint's type through a third resource. The relation's second end takes a
 * box<text>; the target is a box of whatever type the declarer's field holds. Changing that field to another type breaks
 * the link while neither the link's holder nor its target is written. A content declaration cannot extend a code type,
 * and an end that takes any resource fits even a missing type, so a type argument naming another resource's field is
 * how a third resource retypes a link's target.
 */
internal object RetypedTarget {
    private val box = TypeDefinitionId.qualified("test", "box")
    private val holderType = TypeDefinitionId.qualified("test", "typed_holder")
    private val declarerType = TypeDefinitionId.qualified("test", "declarer")
    private val typedLink = TypeDefinitionId.qualified("test", "typed_link")
    private val first = EndpointId(value = "typed:first")
    private val second = EndpointId(value = "typed:second")

    val typed = RelationId(value = "typed")
    val holder = ResourceId(value = "holder")
    val other = ResourceId(value = "other")
    val target = ResourceId(value = "target")
    val declarer = ResourceId(value = "declarer")

    /** The declarer's field whose type the target is a box of. */
    val declared = ValueLocation.of(declarer, ValuePath.root.field("value"))

    /** The link field of [holder], where its link to the target sits. */
    val holderTarget = ValueLocation.of(holder, ValuePath.root.field("target"))

    /** The empty link field of [other], a second holder. */
    val otherTarget = ValueLocation.of(other, ValuePath.root.field("target"))

    /** A link to the target, as a holder stores it. */
    val linkToTarget = linkValue(typedLink.namedUse(), first, target)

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

    private fun declarerRecord(use: TypeUse) =
        AuthoringRecord.of(TypeSelection.of(declarerType.namedUse()), mapOf("value" to DataValue.TypeUseWrapper(use)))

    private fun holderRecord(link: DataValue) = AuthoringRecord.of(TypeSelection.of(holderType.namedUse()), mapOf("target" to link))

    /** The declarer's field holds text, the target is a box of it, the holder links the target and the other holder is empty. */
    val seed =
        mapOf(
            declarer to AuthoringRecord.of(TypeSelection.of(declarerType.namedUse()), mapOf("value" to DataValue.TypeUseWrapper(textUse))),
            target to AuthoringRecord.of(TypeSelection.of(box, mapOf(0 to fieldKey(declarer))), emptyMap()),
            holder to holderRecord(linkToTarget),
            other to holderRecord(DataValue.UNFILLED),
        )

    /**
     * The declarer's field holds an integer, so the target is a box of it, and both holders link the target: two links
     * broken by a third resource, with no relation row stored for either, as a seed stores none.
     */
    val retypedAwaySeed =
        seed +
            mapOf(
                declarer to declarerRecord(intUse),
                other to holderRecord(linkToTarget),
            )

    /** Sets the declarer's field to [use], which the target is then a box of. */
    fun retypeTo(use: TypeUse): EditIntent = EditIntent.createSetValue(at = declared, value = DataValue.TypeUseWrapper(use))

    /**
     * The retype to an integer, guarded as the panel sends set_value: the place it writes and the value it replaces,
     * nothing else.
     */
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

    /** The links the saved state replies with, as an editor receives them. */
    fun RealmFixture.repliedLinks(): List<LinkProjection> =
        unobserved { work -> views.read { it.savedState({ emptyList() }, AuthoringScope.WHOLE, AdmissionWindow.partial(), work) } }.links

    /**
     * Deleting the target, guarded as the panel sends a delete: the target's record, existence and configuration, and the
     * links into it at the end that restricts deleting it, those the saved state replied with.
     */
    fun RealmFixture.deleteTargetAsThePanelSends(): PreparedEdit =
        prepare(listOf(EditIntent.createDeleteResource(id = target))).copy(
            expectations =
                listOf(
                    EditExpectation.createResource(id = target, expected = seed.getValue(target)),
                    EditExpectation.createExists(at = ValueLocation.of(target), expected = true),
                    EditExpectation.createConfiguration(at = ValueLocation.of(target), expected = seed.getValue(target).configuration),
                    EditExpectation.links(
                        target,
                        typed,
                        TraversalDirection.REVERSE,
                        repliedLinks().filterTo(linkedSetOf()) { it.contract == typed && it.second == target },
                    ),
                ),
        )
}

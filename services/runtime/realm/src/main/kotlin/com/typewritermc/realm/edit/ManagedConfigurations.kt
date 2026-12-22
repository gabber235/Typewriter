package com.typewritermc.realm.edit

import com.typewritermc.authoring.chosenArguments
import com.typewritermc.authoring.field
import com.typewritermc.authoring.links
import com.typewritermc.authoring.of
import com.typewritermc.configurations.ConfigurationScopeManagedDefinition
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ManagedConfigurationTargets
import com.typewritermc.realm.authoring.AuthoringFacts
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.linksAtEnd
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.field
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** The local set belongs to a target and an applied style, independently of the generated resource id. */
internal data class ManagedKey(
    val target: ResourceId,
    val style: TypeUse,
) {
    fun expectation(facts: AuthoringFacts): EditExpectation {
        val relation = ManagedConfigurationTargets.id
        val direction = TraversalDirection.REVERSE
        return EditExpectation.links(target, relation, direction, facts.links(target, relation, direction))
    }
}

internal fun AuthoringRecord.managedKey(): ManagedKey? {
    if (configuration.definition != ConfigurationSetDefinition.id) return null
    val style = configuration.chosenArguments[0] ?: return null
    val scope = (field("scope") as? DataValue.NamedWrapper)?.value ?: return null
    if (scope.actualType.definition != ConfigurationScopeManagedDefinition.id) return null
    val payload = scope.payload as? DataValue.RecordWrapper ?: return null
    val link = payload.field("target")?.unwrapNamed() as? DataValue.LinkWrapper ?: return null
    return ManagedKey(link.value.target.resource, style)
}

/** Recheck the proposed state under the save lock, including edits that bypassed operation preparation. */
context(reads: RealmReads)
internal fun AuthoringFacts.managedProblems(changed: Map<ResourceId, AuthoringRecord>): List<ValueProblem> =
    changed.mapNotNull { (id, record) ->
        val key = record.managedKey() ?: return@mapNotNull null
        if (record.hasNoOverrides()) {
            return@mapNotNull ValueProblem(
                location = ValueLocation.of(id).field("values"),
                code = "empty_managed_configuration",
            )
        }
        val incoming = linksAtEnd(key.target, ManagedConfigurationTargets.id, TraversalDirection.REVERSE)
        if (incoming.none { it.first != id && resource(it.first)?.managedKey() == key }) return@mapNotNull null
        ValueProblem(location = ValueLocation.of(id).field("scope"), code = "duplicate_managed_configuration")
    }

/** Only the final state of an edit decides whether a reset removed the last override. */
internal fun emptiedManagedSets(
    intents: List<EditIntent>,
    resources: Map<ResourceId, AuthoringRecord>,
): Set<ResourceId> =
    intents.filterIsInstance<EditIntent.UnsetFieldWrapper>().mapNotNullTo(linkedSetOf()) { reset ->
        if (!reset.value.resetsContribution()) return@mapNotNullTo null
        val id = reset.value.resource
        val record = resources[id] ?: return@mapNotNullTo null
        if (record.managedKey() == null) return@mapNotNullTo null
        id.takeIf { record.hasNoOverrides() }
    }

internal fun ValueLocation.resetsContribution() = (path.segments.firstOrNull() as? PathSegment.FieldWrapper)?.value?.name == "values"

private fun AuthoringRecord.hasNoOverrides() = field("values")?.emptyPatch() != false

/** Empty collections, nulls and unfinished values are assignments. Only nested patches delegate their presence. */
private fun DataValue.emptyPatch(): Boolean {
    if (this !is DataValue.NamedWrapper || value.actualType.definition != StandardTypes.Patch.id) return false
    val record = value.payload as? DataValue.RecordWrapper ?: return false
    return record.value.fields.all { it.value.emptyPatch() }
}

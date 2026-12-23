package com.typewritermc.realm.edit

import com.typewritermc.authoring.chosenArguments
import com.typewritermc.authoring.edit.AuthoringFacts
import com.typewritermc.authoring.edit.hasNoOverrides
import com.typewritermc.authoring.edit.managedKey
import com.typewritermc.authoring.field
import com.typewritermc.authoring.links
import com.typewritermc.authoring.of
import com.typewritermc.configurations.ConfigurationScopeManagedDefinition
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ManagedConfigurationTargets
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

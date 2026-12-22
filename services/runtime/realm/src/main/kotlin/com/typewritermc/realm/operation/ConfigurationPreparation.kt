@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.operation

import com.typewritermc.authoring.CheckedWriteResult
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.append
import com.typewritermc.authoring.descendants
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.checking.InputIdentity
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.configurations.ConfigurationScopeManagedDefinition
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ConfigurationSets
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.configurations.ManagedConfigurationTargets
import com.typewritermc.elements.ElementDefinition
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.Row
import com.typewritermc.formula.values.ConfigurationCursor
import com.typewritermc.formula.values.ConfigurationDefault
import com.typewritermc.formula.values.ConfigurationSources
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.PageDefinition
import com.typewritermc.operations.OperationIdentities
import com.typewritermc.realm.authoring.Fact
import com.typewritermc.realm.authoring.RelationReads
import com.typewritermc.realm.authoring.Singletons
import com.typewritermc.realm.edit.AuthoringPlanRejected
import com.typewritermc.realm.edit.ManagedKey
import com.typewritermc.realm.edit.WorkingViewEditContext
import com.typewritermc.realm.edit.managedKey
import com.typewritermc.types.FORMULA_USE
import com.typewritermc.types.Ref
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.encodeGeneratedDefault
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.resource_operations.ConfigurationChange
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.DeclarationOwner
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** The request names a subject and style. Only the realm selects the set to edit. */
internal class ConfigurationPreparation(
    private val edit: WorkingViewEditContext,
    private val identities: OperationIdentities,
    private val subject: ResourceId,
    private val style: NamedTypeUse,
    private val field: ValuePath,
) {
    private val reads = edit.capturedReads
    private val view get() = reads.view
    private val catalog = view.catalog.checked
    private val key = ManagedKey(subject, style.use)
    private val patch = StandardTypes.Patch.id.namedUse(listOf(style.use))

    suspend fun prepare(action: ConfigurationChange) {
        val slot = eligibleSlot()
        validatePath(action)
        val local = localSet()
        if (action == ConfigurationChange.UNSET && local == null) return
        val section =
            view.read { it.read(Singletons.row(ConfigurationsDefinition.id))?.values?.singleOrNull() }
                ?: reject("configurations_section_missing")
        val value =
            when (action) {
                is ConfigurationChange.SetWrapper -> action.value
                is ConfigurationChange.PinWrapper -> pin(section, slot, action.value)
                ConfigurationChange.UNSET -> null
                else -> reject("configuration_change_invalid")
            }
        val id = local ?: create(section)
        val at = ValueLocation.of(id).field("values").append(field)
        if (value == null) {
            if (view.facts.value(at) != null) edit.session.append(EditIntent.UnsetFieldWrapper(at))
        } else {
            val result = edit.checkedSet(at, value)
            if (result is CheckedWriteResult.Rejected) throw AuthoringPlanRejected(result.problems)
        }
    }

    private fun eligibleSlot(): DeclarationOwner {
        RelationReads(reads).observeForm(subject)
        val record = view.resources[subject] ?: reject("resource_missing")
        val owner = catalog.completeTypeOf(subject, record.configuration)?.use?.named ?: reject("configuration_owner_invalid")
        val slots = view.catalog.extensions.configurations
        // An empty book can configure future pages and elements, even before any are authored.
        val candidates =
            slots
                .filterKeys { consumer ->
                    when {
                        consumer == owner -> {
                            true
                        }

                        owner.definition != BookDefinition.id -> {
                            false
                        }

                        else -> {
                            catalog.isNominalSubtype(consumer.definition, PageDefinition.id) ||
                                catalog.isNominalSubtype(consumer.definition, ElementDefinition.id)
                        }
                    }
                }.values
                .flatten()
        return candidates.firstOrNull { it.use.style == style }?.origin?.owner ?: reject("configuration_unavailable")
    }

    private fun validatePath(action: ConfigurationChange) {
        var current = patch.use
        if (field.segments.isEmpty()) reject("configuration_field_invalid")
        for (segment in field.segments) {
            val name = (segment as? PathSegment.FieldWrapper)?.value?.name ?: reject("configuration_field_invalid")
            if (current.named?.definition != StandardTypes.Patch.id) reject("configuration_field_invalid")
            val resolved = catalog.resolve(current) as? Resolution.Ready ?: reject("configuration_field_invalid")
            current = resolved.value.schema.fields
                .singleOrNull { it.key == name }
                ?.type ?: reject("configuration_field_invalid")
        }
        // A sparse parent has no single supplying source. Pin each complete leaf independently.
        if (action is ConfigurationChange.PinWrapper && current.named?.definition == StandardTypes.Patch.id) {
            reject("configuration_pin_unavailable")
        }
    }

    private fun localSet(): ResourceId? {
        val relation = ManagedConfigurationTargets.id
        val direction = TraversalDirection.REVERSE
        reads.observeInput(InputIdentity.Incoming(subject, relation, direction))
        val matches =
            view.facts.links(subject, relation, direction).map { it.first }.filter {
                RelationReads(reads).observeForm(it)
                view.resources[it]?.managedKey() == key
            }
        if (matches.size > 1) reject("duplicate_managed_configuration")
        return matches.singleOrNull()
    }

    private suspend fun create(section: ResourceId): ResourceId {
        val id = identities.resource("configuration")
        val scopeType = catalog.resolve(ConfigurationScopeManagedDefinition.use.use) as Resolution.Ready
        val scope =
            view.catalog.nativeBindings
                .bind(
                    scopeType.value,
                ).encodeGeneratedDefault(ConfigurationScope.Managed(Ref(subject.toResourceId())))
        val record =
            AuthoringRecord.of(
                TypeSelection.of(ConfigurationSetDefinition.id, mapOf(0 to style.use)),
                mapOf(
                    "name" to DataValue.StringValueWrapper("Local override"),
                    "scope" to scope,
                    "values" to DataValue.named(patch, DataValue.record()),
                ),
            )
        edit.create(id, record)
        val at = ValueLocation.of(section).field("sets")
        val link =
            DataValue.createLink(
                endpoint = ConfigurationSets.contract.first.id,
                target = LinkTarget(resource = id.toSkir(), opposite = null),
            )
        edit.session.append(
            EditIntent.createInsert(at = at, after = null, item = ListItem(id = identities.item("configuration"), value = link)),
        )
        return id.toSkir()
    }

    private fun pin(
        section: ResourceId,
        slot: DeclarationOwner,
        displayed: DataValue,
    ): DataValue {
        val cursor = ConfigurationCursor(ConfigurationSources(section, style.use, subject), slot, field)
        val (source, evidence) = view.read { graph -> graph.read(cursor) to graph.readsOf(cursor) { it is Fact } }
        guardPin(evidence)
        val value =
            if (source == null) {
                view.read { it.read(ConfigurationDefault(style, ValueLocation(resource = section, path = field))) }?.stored?.second
            } else {
                if (source.projection.segments.isNotEmpty()) reject("configuration_pin_unavailable")
                view.facts.value(source.at)
            }
        if (value == null || value == DataValue.UNFILLED) reject("configuration_pin_unavailable")
        if (value != displayed) reject("configuration_pin_changed")
        // Copying a formula would bind inherited at a different point in the chain.
        if (value.descendants().any { (it.value as? DataValue.NamedWrapper)?.actualType == FORMULA_USE }) {
            reject("configuration_pin_unavailable")
        }
        return value
    }

    /** A pin must still reflect the same source chain when the prepared edit is committed. */
    private fun guardPin(evidence: Set<GraphKey<*>>) {
        for (input in evidence) {
            when {
                input is Fact -> {
                    reads.observeInput(input.identity)
                }

                input is Row<*, *, *> && input.table == RecordValues -> {
                    val at = input.key as ValueLocation
                    if (at.path.segments.isEmpty()) {
                        RelationReads(reads).observeForm(at.resource)
                    } else {
                        reads.observeInput(InputIdentity.Value(at))
                    }
                }

                // readsOf includes intermediate queries as well as their inputs.
                input is Query<*, *> -> {
                    Unit
                }

                else -> {
                    reject("configuration_pin_unavailable")
                }
            }
        }
    }

    private fun reject(code: String): Nothing =
        throw AuthoringPlanRejected(listOf(ValueProblem(location = ValueLocation(resource = subject, path = field), code = code)))
}

@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.operation

import com.typewritermc.authoring.CheckedWriteResult
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.append
import com.typewritermc.authoring.edit.AuthoringPlanRejected
import com.typewritermc.authoring.edit.ManagedKey
import com.typewritermc.authoring.edit.managedKey
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.checking.InputIdentity
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.configurations.ConfigurationScopeDefinition
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ConfigurationSets
import com.typewritermc.configurations.ConfigurationTargets
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.configurations.ManagedConfigurationTargets
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.Row
import com.typewritermc.formula.values.ConfigurationCursor
import com.typewritermc.formula.values.ConfigurationDefault
import com.typewritermc.formula.values.ConfigurationSources
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.operations.OperationIdentities
import com.typewritermc.realm.authoring.Fact
import com.typewritermc.realm.authoring.RelationReads
import com.typewritermc.realm.authoring.Singletons
import com.typewritermc.realm.edit.WorkingViewEditContext
import com.typewritermc.types.Ref
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.encodeGeneratedDefault
import com.typewritermc.types.items
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.resource_operations.ConfigurationChange
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.DeclarationOwner
import skirout.editor.v1.type_catalog.ItemId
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
        if (action is ConfigurationChange.NewSetWrapper) return createShared(action.value)
        val slot = eligibleSlot()
        if (action == ConfigurationChange.REMOVE) return remove()
        validatePath(action)
        val direct = view.resources[subject]?.configuration?.definition == ConfigurationSetDefinition.id
        if (direct && action is ConfigurationChange.PinWrapper) reject("configuration_pin_unavailable")
        val local = if (direct) subject else localSet()
        if (action == ConfigurationChange.UNSET && local == null) return
        val section =
            view.read { it.read(Singletons.row(ConfigurationsDefinition.id))?.values?.singleOrNull() }
                ?: reject("configurations_section_missing")
        val value = requested(action, section, slot)
        val managed = ConfigurationScope.Managed(Ref(subject.toResourceId()))
        val id = local ?: create(section, "Local override", managed, after = null)
        val at = ValueLocation.of(id).field("values").append(field)
        if (value == null) {
            if (view.facts.value(at) != null) edit.session.append(EditIntent.UnsetFieldWrapper(at))
        } else {
            val result = edit.checkedSet(at, value)
            if (result is CheckedWriteResult.Rejected) throw AuthoringPlanRejected(result.problems)
        }
    }

    /** The value the change supplies, or null when it removes the field. */
    private fun requested(
        action: ConfigurationChange,
        section: ResourceId,
        slot: DeclarationOwner,
    ): DataValue? =
        when (action) {
            is ConfigurationChange.SetWrapper -> action.value
            is ConfigurationChange.PinWrapper -> pin(section, slot, action.value)
            ConfigurationChange.UNSET -> null
            else -> reject("configuration_change_invalid")
        }

    private fun eligibleSlot(): DeclarationOwner {
        RelationReads(reads).observeForm(subject)
        val record = view.resources[subject] ?: reject("resource_missing")
        val owner = catalog.completeTypeOf(subject, record.configuration)?.use?.named ?: reject("configuration_owner_invalid")
        return view.configurationStyles(owner)[style] ?: reject("configuration_unavailable")
    }

    private fun validatePath(action: ConfigurationChange) {
        if (field.segments.isEmpty()) reject("configuration_field_invalid")
        val current = catalog.contributionType(style, field) ?: reject("configuration_field_invalid")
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

    /**
     * The subject has nothing of this style on itself any more. A set for several targets goes on without it, and one
     * that is left without any target applies nowhere, so it goes too.
     */
    private fun remove() {
        if (field.segments.isNotEmpty()) reject("configuration_field_invalid")
        val relation = ConfigurationTargets.id
        reads.observeInput(InputIdentity.Incoming(subject, relation, TraversalDirection.REVERSE))
        val shared =
            view.facts.links(subject, relation, TraversalDirection.REVERSE).filter { link ->
                RelationReads(reads).observeForm(link.first)
                view.resources[link.first]?.configuration == TypeSelection.of(ConfigurationSetDefinition.id, mapOf(0 to style.use))
            }
        val (alone, others) =
            shared.partition { link ->
                reads.observeInput(InputIdentity.Incoming(link.first, relation, TraversalDirection.FORWARD))
                view.facts.links(link.first, relation, TraversalDirection.FORWARD).all { it.second == subject }
            }
        val unused = listOfNotNull(localSet()) + alone.map { it.first }
        for (link in others) {
            val path = requireNotNull(link.firstLocation) { "A configuration holds its targets itself." }
            val item = path.segments.last() as PathSegment.ItemWrapper
            val list = ValueLocation.of(link.first, ValuePath(segments = path.segments.dropLast(1)))
            edit.session.append(EditIntent.createRemove(at = list, item = item.value.id))
        }
        if (unused.isNotEmpty()) edit.deleteAll(unused.distinct())
    }

    /** A new shared set goes last, so it never takes precedence over an existing one. */
    private suspend fun createShared(request: ConfigurationChange.NewSet) {
        RelationReads(reads).observeForm(subject)
        val section = view.resources[subject] ?: reject("resource_missing")
        val offered = section.configuration.definition == ConfigurationsDefinition.id && style in view.sharedStyles()
        if (!offered || field.segments.isNotEmpty()) reject("configuration_unavailable")
        if (request.name.isBlank()) reject("configuration_name_required")
        val scope = if (request.realm) ConfigurationScope.Realm else ConfigurationScope.Targeted(emptySet())
        val sets = view.facts.value(ValueLocation.of(subject).field("sets"))?.unwrapNamed() as? DataValue.ListValueWrapper
        create(subject, request.name.trim(), scope, after = sets?.items?.lastOrNull()?.id)
    }

    private suspend fun create(
        section: ResourceId,
        name: String,
        scope: ConfigurationScope,
        after: ItemId?,
    ): ResourceId {
        val id = identities.resource("configuration")
        val scopeType = catalog.resolve(ConfigurationScopeDefinition.use.use) as Resolution.Ready
        val storedScope =
            view.catalog.nativeBindings
                .bind(scopeType.value)
                .encodeGeneratedDefault(scope)
        val record =
            AuthoringRecord.of(
                TypeSelection.of(ConfigurationSetDefinition.id, mapOf(0 to style.use)),
                mapOf(
                    "name" to DataValue.StringValueWrapper(name),
                    "scope" to storedScope,
                    "values" to DataValue.named(patch, DataValue.record()),
                ),
            )
        edit.create(id, record)
        val at = ValueLocation.of(section).field("sets")
        val link =
            DataValue.createLink(
                endpoint = ConfigurationSets.contract.first.id,
                target = LinkTarget(resource = id.toSkir(), opposite = null, inlet = null),
            )
        edit.session.append(
            EditIntent.createInsert(at = at, after = after, item = ListItem(id = identities.item("configuration"), value = link)),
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
        if (!value.isPinnable()) {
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

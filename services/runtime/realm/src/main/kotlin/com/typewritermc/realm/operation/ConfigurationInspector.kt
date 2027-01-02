package com.typewritermc.realm.operation

import com.typewritermc.authoring.append
import com.typewritermc.authoring.descendants
import com.typewritermc.authoring.edit.ManagedKey
import com.typewritermc.authoring.edit.managedKey
import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.configurations.isOn
import com.typewritermc.elements.ElementDefinition
import com.typewritermc.formula.values.ConfigurationCursor
import com.typewritermc.formula.values.ConfigurationDefault
import com.typewritermc.formula.values.ConfigurationSources
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.PageDefinition
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.Singletons
import com.typewritermc.types.FORMULA_USE
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.named
import com.typewritermc.types.use
import skirout.editor.v1.presentation.PresentationPartId
import skirout.editor.v1.resource_operations.InspectorField
import skirout.editor.v1.resource_operations.InspectorLayer
import skirout.editor.v1.resource_operations.InspectorSection
import skirout.editor.v1.resource_operations.InspectorSectionId
import skirout.editor.v1.resource_operations.InspectorWriter
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.DeclarationOwner
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

private val configurationPart = PresentationPartId(owner = ConfigurationsDefinition.id, name = "styles")

internal val configurationInspector =
    InspectorContribution(configurationPart) { view, subject, expand ->
        ConfigurationInspector(view, subject).inspect(expand?.section?.subjectType, expand?.path ?: ValuePath.root)
    }

/** Copying a formula can rebind inherited at a different point in the chain. */
internal fun DataValue.isPinnable(): Boolean =
    descendants().none { it.value == DataValue.UNFILLED || (it.value as? DataValue.NamedWrapper)?.actualType == FORMULA_USE }

/** Several slots can share a style. Editing it affects them all, so offer it once. */
internal fun AuthoringView.configurationStyles(owner: NamedTypeUse): Map<NamedTypeUse, DeclarationOwner> {
    val slots = catalog.extensions.configurations
    // The section holds shared sets for other subjects. It is never overridden itself.
    if (owner.definition == ConfigurationsDefinition.id) return emptyMap()
    if (owner.definition == ConfigurationSetDefinition.id) {
        val style = owner.arguments.singleOrNull()?.named ?: return emptyMap()
        val slot = slots.firstOrNull { it.use.style == style } ?: return emptyMap()
        return mapOf(style to slot.origin.owner)
    }
    // An empty book or page can configure what comes in it.
    val within =
        when {
            owner.definition == BookDefinition.id -> listOf(PageDefinition.id, ElementDefinition.id)
            catalog.checked.isNominalSubtype(owner.definition, PageDefinition.id) -> listOf(ElementDefinition.id)
            else -> emptyList()
        }
    val candidates =
        slots.filter { slot ->
            slot.use.isOn(owner, catalog.checked) || within.any { catalog.checked.isNominalSubtype(slot.use.owner.definition, it) }
        }
    return candidates.distinctBy { it.use.style }.associate { it.use.style to it.origin.owner }
}

/** Every style with a consumer can get a shared set, wherever that consumer lives. */
internal fun AuthoringView.sharedStyles(): Set<NamedTypeUse> = catalog.extensions.configurations.mapTo(linkedSetOf()) { it.use.style }

/** Only a concrete nested patch opens into more fields. Collections and selected cases are atomic. */
internal fun CheckedCatalog.contributionType(
    style: NamedTypeUse,
    path: ValuePath,
): TypeUse? {
    var current = StandardTypes.Patch.id.use(listOf(style.use))
    for (segment in path.segments) {
        val name = (segment as? PathSegment.FieldWrapper)?.value?.name ?: return null
        if (current.named?.definition != StandardTypes.Patch.id) return null
        val resolved = resolve(current) as? Resolution.Ready ?: return null
        current = resolved.value.schema.fields
            .singleOrNull { it.key == name }
            ?.type ?: return null
    }
    return current
}

/** Read one level at a time so recursive types only expand when the creator opens them. */
private class ConfigurationInspector(
    private val view: AuthoringView,
    private val subject: ResourceId,
) {
    private val catalog = view.catalog.checked

    fun inspect(
        style: NamedTypeUse?,
        parent: ValuePath,
    ): List<InspectorSection> {
        val record = requireNotNull(view.resources[subject]) { "The inspected resource is missing." }
        val owner = requireNotNull(catalog.completeTypeOf(subject, record.configuration)?.use?.named)
        if (owner.definition == ConfigurationsDefinition.id) {
            require(style == null) { "A style offered for creation has no fields." }
            return view.sharedStyles().map(::creation)
        }
        val eligible = view.configurationStyles(owner)
        require(if (style == null) parent.segments.isEmpty() else style in eligible)
        if (owner.definition == ConfigurationSetDefinition.id) return eligible.keys.map { contribution(it, parent) }
        return view.read { graph ->
            val section = graph.read(Singletons.row(ConfigurationsDefinition.id))?.values?.singleOrNull() ?: return@read emptyList()
            eligible.filterKeys { style == null || style == it }.map { (type, slot) ->
                val sources = ConfigurationSources(section, type.use, subject)
                val ids = graph.read(sources)
                val local = ids.singleOrNull { view.resources[it]?.managedKey() == ManagedKey(subject, type.use) }
                val patch = requireNotNull(catalog.contributionType(type, parent))
                require(patch.named?.definition == StandardTypes.Patch.id)
                val schema = requireNotNull(catalog.resolve(patch) as? Resolution.Ready).value.schema
                val fields =
                    schema.fields.map { member ->
                        val path = parent.field(member.key)
                        field(graph, ConfigurationCursor(sources, slot, path), member.type, local)
                    }
                InspectorSection(
                    id = InspectorSectionId(part = configurationPart, subjectType = type),
                    sources = ids,
                    local = local,
                    fields = fields,
                    writer = InspectorWriter.CONFIGURATION,
                )
            }
        }
    }

    private fun creation(style: NamedTypeUse) =
        InspectorSection(
            id = InspectorSectionId(part = configurationPart, subjectType = style),
            sources = emptyList(),
            local = null,
            fields = emptyList(),
            writer = InspectorWriter.NEW_CONFIGURATION,
        )

    /** A shared set may serve many contexts. Only its own contributions have a single meaning here. */
    private fun contribution(
        style: NamedTypeUse,
        parent: ValuePath,
    ): InspectorSection {
        val patch = requireNotNull(catalog.contributionType(style, parent))
        require(patch.named?.definition == StandardTypes.Patch.id)
        val schema = requireNotNull(catalog.resolve(patch) as? Resolution.Ready).value.schema
        val fields =
            schema.fields.map { member ->
                val path = parent.field(member.key)
                val at = ValueLocation(resource = subject, path = ValuePath.root.field("values").append(path))
                val expandable = member.type.named?.definition == StandardTypes.Patch.id
                val layer =
                    if (expandable) {
                        null
                    } else {
                        view.facts
                            .value(
                                at,
                            )?.let { InspectorLayer(at = at, value = it, during = null, book = null, owner = null) }
                    }
                InspectorField(path = path, type = member.type, layers = listOfNotNull(layer), expandable = expandable, canPin = false)
            }
        return InspectorSection(
            id = InspectorSectionId(part = configurationPart, subjectType = style),
            sources = listOf(subject),
            local = subject,
            fields = fields,
            writer = InspectorWriter.CONFIGURATION,
        )
    }

    private fun field(
        graph: RealmReads,
        cursor: ConfigurationCursor,
        type: TypeUse,
        local: ResourceId?,
    ): InspectorField {
        val expandable = type.named?.definition == StandardTypes.Patch.id
        val layers = if (expandable) emptyList() else layers(graph, cursor, requireNotNull(cursor.sources.style.named))
        val first = layers.firstOrNull()
        val canPin = first != null && (local == null || first.at?.resource != local) && first.value.isPinnable()
        return InspectorField(path = cursor.field, type = type, layers = layers, expandable = expandable, canPin = canPin)
    }

    private fun layers(
        graph: RealmReads,
        start: ConfigurationCursor,
        style: NamedTypeUse,
    ): List<InspectorLayer> =
        buildList {
            var cursor = start
            while (true) {
                val source = graph.read(cursor) ?: break
                add(
                    InspectorLayer(
                        at = source.at,
                        value = requireNotNull(view.facts.value(source.at)),
                        during = null,
                        book = null,
                        owner = view.resources[source.at.resource]?.managedKey()?.target,
                    ),
                )
                cursor = source.inherited.copy(field = start.field)
            }
            val at = ValueLocation(resource = start.sources.section, path = start.field)
            val fallback = graph.read(ConfigurationDefault(style, at))?.stored?.second
            if (fallback != null &&
                fallback != DataValue.UNFILLED
            ) {
                add(InspectorLayer(at = null, value = fallback, during = null, book = null, owner = null))
            }
        }
}

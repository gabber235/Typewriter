package com.typewritermc.formula.values

import com.typewritermc.authoring.append
import com.typewritermc.authoring.chosenArguments
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.configurations.ConfigurationScopeManagedDefinition
import com.typewritermc.configurations.ConfigurationScopeRealmDefinition
import com.typewritermc.configurations.ConfigurationScopeTargetedDefinition
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.Row
import com.typewritermc.identity.InstancePath
import com.typewritermc.types.StandardTypes
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.DeclarationOwner
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The sets for an applied style, starting at [subject] and following its owners. What is in a reusable book then has those of
 * each use on its [path], innermost first, and of what that use is in.
 */
data class ConfigurationSources(
    val section: ResourceId,
    val style: TypeUse,
    val subject: ResourceId,
    val path: InstancePath = InstancePath(),
) : Query<ValueSource, List<ResourceId>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): List<ResourceId> {
        val index = reads.read(ConfigurationIndex(section))
        val sources = linkedSetOf<ResourceId>()
        for (resource in around() + null) sources.addAll(index[Match(style, resource)].orEmpty())
        return sources.toList()
    }

    /** The [subject] and all it is in, nearest first. What several of the books on the way are in comes after all of them. */
    context(reads: QueryReads<ValueSource>)
    private fun around(): List<ResourceId> {
        val uses = path.segments.asReversed().map { ResourceId(value = it) }
        return (listOf(subject) + uses)
            .flatMap { listOf(it) + reads.read(OwnerChain(it)) }
            .asReversed()
            .distinct()
            .asReversed()
    }
}

/** Only an explicit realm scope produces a null target. */
private data class Match(
    val style: TypeUse,
    val target: ResourceId?,
)

/** Track membership, order and scope independently of the values that the sets supply. */
private data class ConfigurationIndex(
    val section: ResourceId,
) : Query<ValueSource, Map<Match, List<ResourceId>>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Map<Match, List<ResourceId>> {
        val root = ValueLocation.of(section)
        val type = shape(root) as? ValueShape.Root
        if (type?.configuration?.definition != ConfigurationsDefinition.id) return emptyMap()
        val index = mutableMapOf<Match, MutableList<ResourceId>>()
        for (id in links(root.field("sets"))) {
            val at = ValueLocation.of(id)
            val selection = (shape(at) as? ValueShape.Root)?.configuration ?: continue
            if (selection.definition != ConfigurationSetDefinition.id) continue
            val style = selection.chosenArguments[0] ?: continue
            for (target in targets(at.field("scope"))) {
                index.getOrPut(Match(style, target)) { mutableListOf() }.add(id)
            }
        }
        return index
    }

    context(reads: QueryReads<ValueSource>)
    private fun targets(at: ValueLocation): List<ResourceId?> =
        when ((shape(at) as? ValueShape.Named)?.type?.definition) {
            ConfigurationScopeRealmDefinition.id -> listOf(null)
            ConfigurationScopeTargetedDefinition.id -> links(at.field("targets"))
            ConfigurationScopeManagedDefinition.id -> listOfNotNull(link(at.field("target")))
            else -> emptyList()
        }

    context(reads: QueryReads<ValueSource>)
    private fun links(at: ValueLocation): List<ResourceId> {
        val items = payload(at) as? ValueShape.Items ?: return emptyList()
        return items.ids.mapNotNull { link(at.item(it)) }
    }

    context(reads: QueryReads<ValueSource>)
    private fun link(at: ValueLocation): ResourceId? {
        val leaf = payload(at) as? ValueShape.Leaf
        return (leaf?.value as? DataValue.LinkWrapper)?.value?.target?.resource
    }

    context(reads: QueryReads<ValueSource>)
    private fun payload(at: ValueLocation): ValueShape? {
        var current = shape(at)
        while (current is ValueShape.Named) current = current.inner
        return current
    }

    context(reads: QueryReads<ValueSource>)
    private fun shape(at: ValueLocation): ValueShape? = reads.read(Row(RecordValues, at))
}

/** One supplied value and where an inherited read from it resumes. */
data class ConfigurationContribution(
    val at: ValueLocation,
    val inherited: ConfigurationCursor,
    val projection: ValuePath,
)

/** Follow a single field through the ordered sources for this use. A missing result leaves the catalog default. */
data class ConfigurationCursor(
    val sources: ConfigurationSources,
    val slot: DeclarationOwner,
    val field: ValuePath,
    private val after: ResourceId? = null,
) : Query<ValueSource, ConfigurationContribution?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): ConfigurationContribution? {
        val chain = reads.read(sources)
        val start = if (after == null) 0 else chain.indexOf(after).takeIf { it >= 0 }?.plus(1) ?: return null
        for (index in start until chain.size) {
            val id = chain[index]
            val at = suppliedAt(id) ?: continue
            // The first field in the stored path is the set's values field.
            val depth = at.path.segments.size - 1
            val held = ValuePath(segments = field.segments.take(depth))
            val projection = ValuePath(segments = field.segments.drop(depth))
            return ConfigurationContribution(at, copy(field = held, after = id), projection)
        }
        return null
    }

    /** Only an omitted child of a patch delegates. An explicit atomic parent masks all lower children. */
    context(reads: QueryReads<ValueSource>)
    private fun suppliedAt(id: ResourceId): ValueLocation? {
        var at = ValueLocation.of(id).field("values")
        for (segment in field.segments) {
            val parent = reads.read(Row(RecordValues, at)) ?: return null
            if (parent !is ValueShape.Named || parent.type.definition != StandardTypes.Patch.id) return at
            at = at.append(segment)
        }
        return at.takeIf { reads.read(Row(RecordValues, it)) != null }
    }
}

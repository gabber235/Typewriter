package com.typewritermc.realm.formula

import com.typewritermc.formula.graph.EachTable
import com.typewritermc.formula.graph.IndexTable
import com.typewritermc.formula.values.OwnerChain
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.formula.values.ValueShape
import com.typewritermc.realm.authoring.RealmEnvironment
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.tracked
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** What one row of [ScopeSaid] says: per level of its resource, its names and includes, and the hooks that failed. */
data class Said(
    val levels: Map<ScopeTarget, LevelSaid>,
    val failures: List<HookFailure>,
)

/**
 * What the hooks say, one row per place that speaks: a resource's root says what its hooks say outside the items of its
 * own lists, and an item of a list a hook runs `each` over says what that item's block says. A row of nothing is left
 * out. Each row reruns only when what it read changes, so renaming one element reruns its own item and no hook.
 */
internal data object ScopeSaid : EachTable<RealmEnvironment, ValueLocation, ValueShape, Said> {
    override val source = RecordValues

    /** Only a resource's root and the items of lists speak. */
    override fun covers(
        key: ValueLocation,
        row: ValueShape,
    ): Boolean =
        key.path.segments
            .lastOrNull()
            .let { it == null || it is PathSegment.ItemWrapper }

    context(reads: RealmReads)
    override fun derive(
        key: ValueLocation,
        row: ValueShape,
    ): Said? {
        val segments = key.path.segments
        if (segments.isEmpty()) return reads.read(DynamicOf(key.resource)).let { Said(it.levels, it.failures) }.orNull()
        val item = (segments.last() as? PathSegment.ItemWrapper)?.value?.id ?: return null
        val list = key.copy(path = ValuePath(segments = segments.dropLast(1)))
        val declared = reads.read(DynamicOf(key.resource)).eaches.filter { it.list == list }
        if (declared.isEmpty()) return null
        val authored = tracked()
        val hooks = extensions.hooks
        val output = DynamicOutputBuilder()
        declared.forEach { output.run(it.hook, hooks[it.hook], authored, key.resource, ItemPick(it.ordinal, item)) }
        return output.build().let { Said(it.levels, it.failures) }.orNull()
    }

    private fun Said.orNull(): Said? =
        takeUnless { failures.isEmpty() && levels.values.all { it.names.isEmpty() && it.includes.isEmpty() } }
}

/** One level of names: the [target] level of [owner]. */
data class LevelKey(
    val owner: ResourceId,
    val target: ScopeTarget,
)

/** [name] on the level [level]. */
data class NameKey(
    val level: LevelKey,
    val name: String,
)

/** [resource] on the level [level], to find the names it goes by there. */
data class HolderKey(
    val level: LevelKey,
    val resource: ResourceId,
)

internal fun LevelKey.named(name: String) = NameKey(this, name)

/** Every name a level holds directly, each filed with the resources it means there, by the row of [ScopeSaid] that said it. */
internal data object ScopeNames : IndexTable<RealmEnvironment, ValueLocation, Said, NameKey, Set<ResourceId>> {
    override val source = ScopeSaid

    context(reads: RealmReads)
    override fun entries(
        key: ValueLocation,
        row: Said,
    ): Map<NameKey, Set<ResourceId>> =
        buildMap {
            row.levels.forEach { (target, level) ->
                level.names.forEach { (name, ids) -> put(LevelKey(key.resource, target).named(name), ids) }
            }
        }
}

/** The names each resource goes by on a level directly: [ScopeNames] the other way around, for showing a stored reference. */
internal data object ScopeHolders : IndexTable<RealmEnvironment, ValueLocation, Said, HolderKey, Set<String>> {
    override val source = ScopeSaid

    context(reads: RealmReads)
    override fun entries(
        key: ValueLocation,
        row: Said,
    ): Map<HolderKey, Set<String>> {
        val held = linkedMapOf<HolderKey, MutableSet<String>>()
        row.levels.forEach { (target, level) ->
            level.names.forEach { (name, ids) ->
                ids.forEach {
                    held.getOrPut(HolderKey(LevelKey(key.resource, target), it)) { linkedSetOf() } +=
                        name
                }
            }
        }
        return held
    }
}

/** The owners whose contents each level includes. */
internal data object ScopeIncludes : IndexTable<RealmEnvironment, ValueLocation, Said, LevelKey, Set<ResourceId>> {
    override val source = ScopeSaid

    context(reads: RealmReads)
    override fun entries(
        key: ValueLocation,
        row: Said,
    ): Map<LevelKey, Set<ResourceId>> =
        row.levels
            .filterValues { it.includes.isNotEmpty() }
            .entries
            .associate { (target, level) -> LevelKey(key.resource, target) to level.includes }
}

/** The hooks that failed on each resource, at its root or in one item's block. */
internal data object HookFailures : IndexTable<RealmEnvironment, ValueLocation, Said, ResourceId, List<HookFailure>> {
    override val source = ScopeSaid

    context(reads: RealmReads)
    override fun entries(
        key: ValueLocation,
        row: Said,
    ): Map<ResourceId, List<HookFailure>> = if (row.failures.isEmpty()) emptyMap() else mapOf(key.resource to row.failures)
}

/** Every hook failure on [resource], in a stable order. */
context(reads: RealmReads)
internal fun hookFailures(resource: ResourceId): List<HookFailure> =
    reads
        .read(HookFailures.row(resource))
        .orEmpty()
        .values
        .flatten()
        .sortedWith(compareBy({ it.message }, { it.origin.toString() }))

/** The levels a formula at [at] looks names up in, nearest first: its own field's scope, then each owner's contents. */
context(reads: RealmReads)
internal fun levelsAt(at: ValueLocation): List<LevelKey> {
    val own = at.path.rootField()?.let { LevelKey(at.resource, ScopeTarget.Field(it)) }
    return listOfNotNull(own) + reads.read(OwnerChain(at.resource)).map { LevelKey(it, ScopeTarget.Contents) }
}

/** [level] and every level it includes, also through what those include, each once, so an include loop ends. */
context(reads: RealmReads)
internal fun withIncludes(level: LevelKey): Set<LevelKey> {
    val seen = linkedSetOf(level)
    val pending = ArrayDeque(listOf(level))
    while (pending.isNotEmpty()) {
        reads.read(ScopeIncludes.row(pending.removeFirst())).orEmpty().values.flatten().forEach { owner ->
            val included = LevelKey(owner, ScopeTarget.Contents)
            if (seen.add(included)) pending += included
        }
    }
    return seen
}

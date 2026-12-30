package com.typewritermc.realm.formula

import com.typewritermc.formula.graph.EachTable
import com.typewritermc.formula.graph.IndexTable
import com.typewritermc.formula.values.OwnerChain
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.ValueShape
import com.typewritermc.realm.authoring.ImportedBookNames
import com.typewritermc.realm.authoring.ImportedBooks
import com.typewritermc.realm.authoring.RealmEnvironment
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.importerOf
import com.typewritermc.realm.authoring.isReused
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

/** The names each level holds directly, each with the resources it means there, for whoever reads whole levels. */
internal data object NamesOnLevels : IndexTable<RealmEnvironment, ValueLocation, Said, LevelKey, Map<String, Set<ResourceId>>> {
    override val source = ScopeSaid

    context(reads: RealmReads)
    override fun entries(
        key: ValueLocation,
        row: Said,
    ): Map<LevelKey, Map<String, Set<ResourceId>>> =
        row.levels
            .filterValues { it.names.isNotEmpty() }
            .entries
            .associate { (target, level) -> LevelKey(key.resource, target) to level.names }
}

/**
 * Where a formula at [at] looks names up before its imports, nearest first: its own field's scope, then each owner's
 * contents. Each level comes with every level it includes, and the names of all of them count as one level. What holds the
 * overrides of a resource also sees the book of that resource. A level is only read when it is asked for.
 */
context(reads: RealmReads)
internal fun levelsAt(at: ValueLocation): Sequence<Set<LevelKey>> {
    val own = at.path.rootField()?.let { LevelKey(at.resource, ScopeTarget.Field(it)) }
    val owners = reads.read(OwnerChain(at.resource)) + listOfNotNull(importerOf(at.resource))
    return (
        listOfNotNull(own) +
            (owners.toSet() - at.resource).map {
                LevelKey(it, ScopeTarget.Contents)
            }
    ).asSequence().map { withIncludes(it) }
}

/** What the books imported where [at] sits go by there, each name with the books it means. No reusable book is among them. */
context(reads: RealmReads)
internal fun bookNamesAt(at: ValueLocation): Map<String, Set<ResourceId>> =
    importerOf(at.resource)?.let { reads.read(ImportedBookNames(it)) }.orEmpty()

/** What the reusable books imported where [at] sits go by there, each name with the books it means. */
context(reads: RealmReads)
internal fun reusableBookNamesAt(at: ValueLocation): Map<String, Set<ResourceId>> =
    importerOf(at.resource)?.let { reads.read(ImportedBookNames(it, reusable = true)) }.orEmpty()

/** Every name the books imported where [at] sits hold, each with what it means in any of them: the level after all of [levelsAt]. */
context(reads: RealmReads)
internal fun importedNamesAt(at: ValueLocation): Map<String, Set<ResourceId>> =
    importerOf(at.resource)?.let { reads.read(ImportedNames(it)) }.orEmpty()

/**
 * Every name in the contents of the book [resource], with what it means there, for the books that import it. A reusable book
 * gives none: what it shows is read of one of its uses.
 */
internal data class NamesInBook(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<Map<String, Set<ResourceId>>> {
    context(reads: RealmReads)
    override fun compute(): Map<String, Set<ResourceId>> =
        if (isReused(resource)) {
            emptyMap()
        } else {
            contentsOf(resource).flatMap { reads.read(NamesOnLevels.row(it)).orEmpty().values }.together()
        }
}

/** Every name in the books [resource] imports, and those of the reusable ones among them. One answer for every formula there, so a lookup does not visit each book. */
private data class ImportedNames(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<Map<String, Set<ResourceId>>> {
    context(reads: RealmReads)
    override fun compute(): Map<String, Set<ResourceId>> =
        (
            reads.read(ImportedBooks(resource)).map { reads.read(NamesInBook(it)) } +
                reads.read(ImportedBookNames(resource, reusable = true))
        ).together()
}

private fun List<Map<String, Set<ResourceId>>>.together(): Map<String, Set<ResourceId>> {
    val names = hashMapOf<String, MutableSet<ResourceId>>()
    forEach { held -> held.forEach { (name, ids) -> names.getOrPut(name) { linkedSetOf() } += ids } }
    return names
}

/** The contents of [book] as one level, with every level they include. */
context(reads: RealmReads)
internal fun contentsOf(book: ResourceId): Set<LevelKey> = withIncludes(LevelKey(book, ScopeTarget.Contents))

/** [level] and every level it includes, also through what those include, each once, so an include loop ends. */
context(reads: RealmReads)
private fun withIncludes(level: LevelKey): Set<LevelKey> {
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

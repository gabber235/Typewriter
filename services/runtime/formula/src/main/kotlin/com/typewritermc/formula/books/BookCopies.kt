package com.typewritermc.formula.books

import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.formula.chain.USE_VALUES
import com.typewritermc.formula.chain.outlet
import com.typewritermc.library.Book
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.BookUse
import com.typewritermc.library.BookUseDefinition
import com.typewritermc.library.Inlet
import com.typewritermc.library.Reusable
import com.typewritermc.library.ReusableDefinition
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.field
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.compiled_content.CompilationContext
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledEdgeOrigin
import skirout.editor.v1.compiled_content.CompiledRelationOrigin
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.compiled_content.InstancePath
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The copies that the uses of reusable books make of what is in those books. A publication holds every book once, with its
 * [records], what [owns][owners] each of them and which other books each one [imports]. A copy has the ids of the uses it is for as its path, outermost first, and
 * shares its record with every other copy. A reusable book has no copy of its own, so it never runs by itself.
 */
class BookCopies(
    private val records: Map<ResourceId, AuthoringRecord>,
    private val owners: Map<ResourceId, ResourceId>,
    private val catalog: CheckedCatalog,
    private val imports: Map<ResourceId, Collection<ResourceId>> = emptyMap(),
) {
    private val homes = HashMap<ResourceId, ResourceId>()
    private val reusable = records.filterValues { it.isReusable }.keys
    private val firsts = reusable.mapNotNullTo(hashSetOf()) { records.getValue(it).firstUse() }
    private val members = records.keys.groupBy(::homeOf)
    private val uses = members.mapValues { (_, resources) -> resources.filter(::isUse).mapNotNull(::bookOf) }
    private val paths = pathsOfHomes()

    /** The key of every resource that runs, each copy its own. */
    val keys: List<CompiledResourceKey> =
        members.flatMap { (home, resources) ->
            paths[home].orEmpty().flatMap { path -> resources.map { it.at(path) } }
        }

    /** Whether [resource] is in a reusable book, so that each use has one of its own. */
    fun isCopied(resource: ResourceId): Boolean = homeOf(resource) in reusable

    /** The path of each copy of [resource]. What is in no reusable book is there once, with an empty one. */
    fun pathsOf(resource: ResourceId): Set<List<String>> = paths[homeOf(resource)].orEmpty()

    /**
     * The uses of the reusable [book] that what is in the book of [from] can name: those of that book itself and of the books it
     * imports. One inside another reusable book is not among them, since only that book knows of it.
     */
    fun usesNamedFrom(
        from: ResourceId,
        book: ResourceId,
    ): List<ResourceId> {
        val home = homeOf(from)
        return (listOf(home) + (imports[home].orEmpty() - reusable))
            .distinct()
            .flatMap { uses[it].orEmpty() }
            .filter { (_, used) -> used == book }
            .map { (use) -> use }
            .sortedBy { it.value }
    }

    /**
     * Whether what the copy of [variable] at [at] keeps is followed by the copy of [entry] at [path]. One in the same book follows
     * that of its own use. One outside of it follows every use it can name.
     */
    fun follows(
        entry: ResourceId,
        path: List<String>,
        variable: ResourceId,
        at: List<String>,
    ): Boolean {
        val book = homeOf(variable)
        if (book !in reusable) return at.isEmpty()
        val own = pathOf(variable, path)
        if (own.isNotEmpty()) return own == at
        val use = at.lastOrNull()?.let { ResourceId(value = it) } ?: return false
        return use in usesNamedFrom(entry, book) && pathOf(use, path) == at.dropLast(1)
    }

    /**
     * The path of the copy of [resource] that is meant where [path] runs: of the innermost use around it whose book has it.
     * What is in no reusable book is there once, and has none.
     */
    fun pathOf(
        resource: ResourceId,
        path: List<String>,
    ): List<String> {
        if (path.isEmpty()) return path
        val there = paths[homeOf(resource)].orEmpty()
        return (path.size downTo 0).map(path::take).firstOrNull { it in there }.orEmpty()
    }

    /**
     * What the rows of a copy at [path] call it. The first use of a book that was made from entries took their place, so
     * it is not among that, and finds what was saved before there was a book.
     */
    fun savedPath(path: List<String>): List<String> = if (firsts.isEmpty()) path else path.filterNot { it in firsts }

    /** The path of the copy of [resource] whose rows say [saved], or null when there is none, as after its use was deleted. */
    fun copySavedAs(
        resource: ResourceId,
        saved: List<String>,
    ): List<String>? = pathsOf(resource).firstOrNull { savedPath(it) == saved }

    /**
     * Where the use that makes the copy of [resource] at [path] fills in what [resource] gives, or null when it leaves that
     * to the book.
     */
    fun givenBy(
        resource: ResourceId,
        path: List<String>,
    ): ValueLocation? {
        val use = path.lastOrNull()?.let { ResourceId(value = it) } ?: return null
        val given = (records[use]?.field(USE_VALUES)?.unwrapNamed() as? DataValue.RecordWrapper)?.value?.field(resource.value)
        if (given == null || given == DataValue.NULL || given == DataValue.UNFILLED) return null
        return ValueLocation(resource = use, path = ValuePath.root.field(USE_VALUES).field(resource.value))
    }

    /** The book, with its own path, in which the innermost use of [path] stands, or null when [path] is in no use. */
    fun bookAround(path: List<String>): Pair<ResourceId, List<String>>? {
        val use = path.lastOrNull()?.let { ResourceId(value = it) } ?: return null
        return homeOf(use) to path.dropLast(1)
    }

    /** What the published [edge] links in every copy of whoever holds it. */
    fun copiesOf(edge: CompiledEdge): List<CopiedLink> {
        val origin = (edge.origin as? CompiledEdgeOrigin.RelationWrapper)?.value ?: return emptyList()
        // The end that stores the link says in which copies it is.
        val first = origin.firstLocation != null || origin.secondLocation == null
        val holder = if (first) edge.source.source else edge.target.source
        val target = if (first) edge.target.source else edge.source.source
        return paths[homeOf(holder)].orEmpty().map { path ->
            val from = origin.outletOf(holder, path, first) ?: holder.at(path)
            val at = if (first) origin.firstLocation else origin.secondLocation
            origin.inlet?.let { behind(target, it, path, from, at) } ?: CopiedLink(from, at, target.at(pathOf(target, path)))
        }
    }

    /** The copy of the outlet that this link of the use [holder] hangs behind, or null when it is another link. */
    private fun CompiledRelationOrigin.outletOf(
        holder: ResourceId,
        path: List<String>,
        first: Boolean,
    ): CompiledResourceKey? {
        val outlet = (if (first) firstLocation else secondLocation)?.outlet ?: return null
        return if (isUse(holder)) outlet.toSkir().at(path + holder.value) else null
    }

    /** What the [inlet] of [use] leads to in the copy it makes, as seen from [path], or null when that is nothing. */
    private fun behind(
        use: ResourceId,
        inlet: ResourceId,
        path: List<String>,
        holder: CompiledResourceKey,
        at: ValuePath?,
    ): CopiedLink? {
        var through = inlet
        var within = pathOf(use, path) + use.value
        val passed = linkedSetOf<ResourceId>()
        while (passed.add(through)) {
            val point = records[through] ?: return null
            val next = point.linkIn(Inlet::leadsTo.name) ?: return null
            through = next.inlet
                ?: return CopiedLink(holder, at, next.resource.at(within), passed.map { records.getValue(it).replacedInputs() })
            within = within + next.resource.value
        }
        return null
    }

    private fun isUse(resource: ResourceId) = records[resource]?.isA(BookUseDefinition.id, catalog) == true

    /** The book that [resource] is in, or whatever else owns it in the end. */
    private fun homeOf(resource: ResourceId): ResourceId =
        homes.getOrPut(resource) {
            val passed = hashSetOf(resource)
            var home = resource
            // The library around the books holds them all, so it says nothing of which one this is in.
            while (records[home]?.configuration?.definition != BookDefinition.id) home = owners[home]?.takeIf(passed::add) ?: break
            home
        }

    private fun pathsOfHomes(): Map<ResourceId, Set<List<String>>> {
        val found = HashMap<ResourceId, MutableSet<List<String>>>()
        val pending = ArrayDeque(members.keys.filter { it !in reusable }.map { Copied(it, emptyList(), emptySet()) })
        while (pending.isNotEmpty()) {
            val copied = pending.removeFirst()
            found.getOrPut(copied.home, ::linkedSetOf) += copied.path
            uses[copied.home].orEmpty().forEach { (use, book) ->
                check(book !in copied.within) { "The book ${book.value} is used inside itself." }
                pending += Copied(book, copied.path + use.value, copied.within + book)
            }
        }
        return found
    }

    /** One copy of the book [home], which is [within] these books. */
    private class Copied(
        val home: ResourceId,
        val path: List<String>,
        val within: Set<ResourceId>,
    )

    /** This use with its book, or null while that is not one to make copies of. */
    private fun bookOf(use: ResourceId): Pair<ResourceId, ResourceId>? =
        records
            .getValue(use)
            .linkIn(BookUse::book.name)
            ?.resource
            ?.takeIf { it in reusable }
            ?.let { use to it }
}

/** The use that took the place of what this reusable book was made from. */
private fun AuthoringRecord.firstUse(): String? {
    val setting = field(Book::reuse.name)?.unwrapNamed() as? DataValue.RecordWrapper
    return (setting?.value?.field(Reusable::first.name)?.unwrapNamed() as? DataValue.StringValueWrapper)?.value
}

/** Whether this is a book that only runs where another book uses it. */
val AuthoringRecord.isReusable: Boolean
    get() = saysReusable(field(Book::reuse.name))

/** Whether [reuse], what a book stores in its field for that, makes it a reusable one. */
internal fun saysReusable(reuse: DataValue?): Boolean =
    (reuse as? DataValue.NamedWrapper)?.value?.actualType?.definition == ReusableDefinition.id

/**
 * One copy of a published link: [holder] stores it at the place [at] in itself and it leads [to] another copy, or for an
 * outlet the use that makes it does. A link through inlets fills in what those [replaced] by now, in this order.
 */
data class CopiedLink(
    val holder: CompiledResourceKey,
    val at: ValuePath?,
    val to: CompiledResourceKey,
    private val replaced: List<Map<String, String>> = emptyList(),
) {
    /** The input that the one this link calls [input] stands for now. */
    fun input(input: String): String = replaced.fold(input) { id, inlet -> inlet[id] ?: id }
}

private fun ResourceId.at(path: List<String>) =
    CompiledResourceKey(source = this, context = CompilationContext(instancePath = InstancePath(segments = path)))

package com.typewritermc.engine.runtime

import com.typewritermc.library.BookDefinition
import com.typewritermc.library.isImportRule
import com.typewritermc.types.canonicalText
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.reasons
import com.typewritermc.types.catalog.storedDefinitions
import com.typewritermc.types.fieldMap
import com.typewritermc.types.ownsResources
import com.typewritermc.types.relation
import skirout.editor.v1.catalog.DeclarationStatus
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledEdgeOrigin
import skirout.editor.v1.compiled_content.CompiledResource
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.compiled_content.RuntimeCompilationFacts
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import java.util.logging.Logger

/** What an engine does with published content that uses types it does not have. */
enum class ContentSupport {
    /** The content was compiled for this engine, so a type it lacks is a fault and refuses the whole publication. */
    COMPLETE,

    /**
     * The content was compiled for another engine. Every book that uses a type this engine lacks is left out as a whole,
     * and the other books run. Content that is malformed or disagrees with this engine still refuses the publication.
     */
    PER_BOOK,
}

/**
 * A book the engine does not run, or a unit outside every book such as a configuration set. It uses [unknownTypes], which
 * the engine does not have, or it is a book that links to the left out books [needs].
 */
data class LeftOutContent(
    val name: String,
    val unknownTypes: Set<TypeDefinitionId> = emptySet(),
    val needs: Set<String> = emptySet(),
) {
    val reason: String =
        if (unknownTypes.isNotEmpty()) {
            "this engine does not have the types ${unknownTypes.joinToString { it.canonicalText }}"
        } else {
            "it links to ${needs.joinToString()}, which this engine leaves out"
        }
}

/** Says what the engine does not run and why. */
internal fun List<LeftOutContent>.report(log: Logger) = forEach { log.info("Left out published content ${it.name}: ${it.reason}.") }

/** The [facts] an engine runs, without any link to the content in [leftOut]. */
internal class SupportedContent(
    val facts: List<RuntimeCompilationFacts>,
    val leftOut: List<LeftOutContent>,
)

/**
 * Splits these shards into what an engine with the types of [catalog] runs and the books it leaves out.
 *
 * Only a type the shard declares and the catalog does not know makes a book unsupported. A left out shard still has to
 * declare everything it names and agree with the catalog about the types and relations both know.
 */
internal fun List<RuntimeCompilationFacts>.supportedBy(
    catalog: CheckedCatalog,
    relations: Collection<RelationContract>,
): SupportedContent {
    val lacking =
        map { facts -> facts to facts.types.map { it.id }.filterTo(linkedSetOf(), catalog::lacks) }
            .filter { (_, types) -> types.isNotEmpty() }
    if (lacking.isEmpty()) return SupportedContent(this, emptyList())

    forEach { it.requireRelationsCovered() }
    lacking.forEach { (facts) -> facts.requireConsistentWith(catalog, relations) }
    val units = ContentUnits(this, relations)
    val unknownTypes = linkedMapOf<CompiledResourceKey, Set<TypeDefinitionId>>()
    lacking.forEach { (facts, types) -> unknownTypes.merge(units.of(facts.root), types) { known, more -> known + more } }
    val needs = units.booksLinkingTo(unknownTypes.keys)
    val leftOut = unknownTypes.keys + needs.keys
    return SupportedContent(
        filter { units.of(it.root) !in leftOut }.map { facts -> facts.withoutLinksTo { units.of(it) in leftOut } },
        unknownTypes.map { (unit, types) -> LeftOutContent(units.name(unit), unknownTypes = types) } +
            needs.map { (unit, needed) -> LeftOutContent(units.name(unit), needs = needed.mapTo(linkedSetOf(), units::name)) },
    )
}

/**
 * Whether no artifact of this engine declares [id]. A declared type that is broken is a fault of the engine instead, and
 * a creator's type travels with the content.
 */
private fun CheckedCatalog.lacks(id: TypeDefinitionId): Boolean =
    id.contentOwner() == null &&
        (definition(id) as? DeclarationStatus.UnavailableWrapper)?.reasons.orEmpty().any { it.code == "unknown_definition" }

/** Which unit each published resource belongs to: the book that owns it, or the shard root when no book does. */
private class ContentUnits(
    facts: List<RuntimeCompilationFacts>,
    relations: Collection<RelationContract>,
) {
    private val importRules = relations.filter { it.isImportRule }.mapTo(hashSetOf()) { it.id }
    private val records: Map<CompiledResourceKey, CompiledResource> = facts.recordsByKey()
    private val roots = facts.flatMap { shard -> shard.resources.map { it.key to shard.root } }.toMap()
    private val edges: Set<CompiledEdge> = facts.flatMapTo(linkedSetOf()) { it.edges }
    private val owners =
        facts
            .flatMap { shard ->
                val owning = shard.relations.filter { it.ownsResources }.mapTo(hashSetOf()) { it.relation }
                shard.edges.filter { it.relation in owning }
            }.associate { it.target to it.source }
    private val units = records.keys.associateWith { key -> bookOf(key) ?: roots.getValue(key) }

    /** The unit of [key], or [key] itself when it is not published. */
    fun of(key: CompiledResourceKey): CompiledResourceKey = units[key] ?: key

    fun name(unit: CompiledResourceKey): String {
        val id = unit.source.value
        val title = (records[unit]?.value?.payload as? DataValue.RecordWrapper)?.value?.fieldMap?.get("title")
        return if (isBook(unit) && title is DataValue.StringValueWrapper) "\"${title.value}\" ($id)" else id
    }

    /**
     * Every book that stores a link into one of [leftOut], directly or through another such book, with the units it links
     * to. Importing or excluding a book is not using it, so those links do not count. A unit outside every book stays:
     * it serves all books, and its links to absent content match nothing.
     */
    fun booksLinkingTo(leftOut: Set<CompiledResourceKey>): Map<CompiledResourceKey, Set<CompiledResourceKey>> {
        val uses = edges.filterNot { it.relation in importRules }
        val links = uses.flatMap { it.storedLinks() }.filter { (holder, target) -> holder != target && isBook(holder) }
        val found = linkedMapOf<CompiledResourceKey, Set<CompiledResourceKey>>()
        do {
            val absent = leftOut + found.keys
            val more =
                links
                    .filter { (holder, target) -> holder !in absent && target in absent }
                    .groupBy({ it.first }, { it.second })
                    .mapValues { it.value.toSet() }
            found += more
        } while (more.isNotEmpty())
        return found
    }

    /** This edge as the units that store it, each with the unit it points at. */
    private fun CompiledEdge.storedLinks(): List<Pair<CompiledResourceKey, CompiledResourceKey>> {
        val link = (origin as? CompiledEdgeOrigin.RelationWrapper)?.value ?: return emptyList()
        return listOfNotNull(
            link.firstLocation?.let { of(source) to of(target) },
            link.secondLocation?.let { of(target) to of(source) },
        )
    }

    private fun bookOf(key: CompiledResourceKey): CompiledResourceKey? {
        val visited = hashSetOf<CompiledResourceKey>()
        var current: CompiledResourceKey? = key
        while (current != null && visited.add(current)) {
            if (isBook(current)) return current
            current = owners[current]
        }
        return null
    }

    private fun isBook(key: CompiledResourceKey): Boolean = records[key]?.actualType?.definition == BookDefinition.id
}

/** These facts without the edges at a resource that is [absent], and without the relations only those edges used. */
private fun RuntimeCompilationFacts.withoutLinksTo(absent: (CompiledResourceKey) -> Boolean): RuntimeCompilationFacts {
    val (dropped, kept) = edges.partition { absent(it.source) || absent(it.target) }
    val unused = dropped.mapTo(hashSetOf()) { it.relation } - kept.mapTo(hashSetOf()) { it.relation }
    return copy(edges = kept, relations = relations.filterNot { it.relation in unused })
}

/**
 * Checks what can be checked about a shard this engine lacks types for: it declares exactly the types its resources
 * reach, and what [catalog] and [known] also declare means the same there.
 */
private fun RuntimeCompilationFacts.requireConsistentWith(
    catalog: CheckedCatalog,
    known: Collection<RelationContract>,
) {
    val declared = types.associateBy { it.id }
    require(declared.size == types.size) { "Compiled runtime facts contain duplicate type declarations." }
    types.filter { it.id.contentOwner() == null && !catalog.lacks(it.id) }.forEach { compiled ->
        val accepted = catalog.declaration(compiled.id)
        require(accepted is Resolution.Ready && accepted.value == compiled) {
            "Compiled type meaning differs from the accepted runtime catalog: ${compiled.id}."
        }
    }
    val pending = ArrayDeque(storedTypes().flatMap { it.storedDefinitions() })
    val reached = hashSetOf<TypeDefinitionId>()
    while (pending.isNotEmpty()) {
        val id = pending.removeFirst()
        if (!reached.add(id)) continue
        pending += requireNotNull(declared[id]) { "Compiled content names a type it does not declare: $id." }.storedDefinitions()
    }
    require(reached == declared.keys) { "Compiled runtime type facts do not equal the accepted declaration closure." }
    val contracts = known.associateBy(RelationContract::id)
    relations.forEach { fact ->
        val contract = contracts[fact.relation] ?: return@forEach
        require(fact.ownsResources == contract.ownsResources) {
            "Compiled relation ownership differs from the accepted runtime catalog."
        }
    }
}

package com.typewritermc.discovery

import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate

/** An output called [name], whose [type] can hold the type parameters of the type that declares it. */
data class OutputDeclaration(
    val name: String,
    val type: TypeTemplate,
    val optional: Boolean,
)

/** What following a link in [field] gives, for every resource of [definition] and its subtypes. */
data class LinkDeclaration(
    val definition: TypeDefinitionId,
    val field: String,
    val outputs: List<OutputDeclaration>,
)

/** The links in [field] of every resource of [definition] and its subtypes. */
data class LinkField(
    val definition: TypeDefinitionId,
    val field: String,
)

/**
 * What the loaded extensions say about chains: the [relations] whose links lead one on, the types whose resources can
 * begin one ([beginnings]), what the [links] of a type give the entries after them, and which links are followed only
 * when the entry was refused ([refusals]).
 */
data class ChainDeclarations(
    val relations: Set<RelationId>,
    val beginnings: Set<TypeDefinitionId>,
    val links: List<LinkDeclaration>,
    val refusals: Set<LinkField> = emptySet(),
) {
    companion object {
        val NONE = ChainDeclarations(emptySet(), emptySet(), emptyList())
    }
}

/** Joins what each provider says about chains, given the types [declared] by any artifact. */
internal class ChainCollection(
    private val declared: Map<TypeDefinitionId, List<OwnedTypeDeclaration>>,
) {
    private val relations = linkedSetOf<RelationId>()
    private val beginnings = mutableListOf<Pair<OwnedDynamic, TypeDefinitionId>>()
    private val links = mutableListOf<Pair<OwnedDynamic, LinkDeclaration>>()
    private val refusals = mutableListOf<Pair<OwnedDynamic, LinkField>>()

    fun add(
        owned: OwnedDynamic,
        said: ChainDeclarations,
    ) {
        relations += said.relations
        said.beginnings.forEach { beginnings += owned to it }
        said.links.forEach { links += owned to it }
        said.refusals.forEach { refusals += owned to it }
    }

    /** Everything said, without what is rejected, which is added to [failures]. */
    fun collect(failures: MutableList<DynamicRegistrationFailure>): ChainDeclarations {
        fun OwnedDynamic.owns(definition: TypeDefinitionId): Boolean {
            if (declared[definition].orEmpty().any { it.origin.artifact == origin.artifact }) return true
            val message = "Only the artifact that declares $definition may say how chains pass it."
            failures += DynamicRegistrationFailure(this, "chain_foreign_type", IllegalArgumentException(message))
            return false
        }
        return ChainDeclarations(
            relations.toSet(),
            beginnings.filter { (owned, definition) -> owned.owns(definition) }.mapTo(linkedSetOf()) { (_, definition) -> definition },
            links.filter { (owned, link) -> owned.owns(link.definition) }.withoutRepeats(failures),
            refusals.filter { (owned, refusal) -> owned.owns(refusal.definition) }.mapTo(linkedSetOf()) { (_, refusal) -> refusal },
        )
    }

    /**
     * Keeps one output of each name per link field of every type. A subtype has the outputs of the types above it, so of
     * two with one name the one declared higher up stays, and of two as high the one registered first.
     */
    private fun List<Pair<OwnedDynamic, LinkDeclaration>>.withoutRepeats(
        failures: MutableList<DynamicRegistrationFailure>,
    ): List<LinkDeclaration> {
        val lineages = declared.keys.associateWith(::lineageOf)
        val kept = mutableListOf<LinkDeclaration>()
        sortedBy { (_, link) -> lineages.getValue(link.definition).size }.forEach { (owned, link) ->
            val (repeated, fresh) =
                link.outputs.partition { output ->
                    kept.any { other ->
                        other.field == link.field &&
                            other.outputs.any { it.name == output.name } &&
                            lineages.values.any { link.definition in it && other.definition in it }
                    }
                }
            repeated.forEach {
                val message = "The links in ${link.field} of ${link.definition} already give an output called ${it.name}."
                failures += DynamicRegistrationFailure(owned, "duplicate_output", IllegalStateException(message))
            }
            kept += link.copy(outputs = fresh)
        }
        return kept
    }

    /** [definition] and every type above it. */
    private fun lineageOf(definition: TypeDefinitionId): Set<TypeDefinitionId> {
        val lineage = linkedSetOf<TypeDefinitionId>()
        val pending = ArrayDeque(listOf(definition))
        while (pending.isNotEmpty()) {
            val current = pending.removeFirst()
            if (!lineage.add(current)) continue
            declared[current].orEmpty().forEach { declaration -> declaration.definition.parents.forEach { pending += it.definition } }
        }
        return lineage
    }
}

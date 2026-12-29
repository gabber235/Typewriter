package com.typewritermc.discovery

import com.typewritermc.formula.FilledInputDefinition
import com.typewritermc.formula.InputValueDefinition
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.template
import skirout.editor.v1.catalog.ChainField
import skirout.editor.v1.catalog.ChainInput
import skirout.editor.v1.catalog.ChainInputs
import skirout.editor.v1.catalog.PublishedType
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse

/** An output called [name], whose [type] can hold the type parameters of the type that declares it. */
data class OutputDeclaration(
    val name: String,
    val type: TypeTemplate,
)

/**
 * What following a link in [field] gives, for every resource of [definition] and its subtypes: the [outputs], and each field
 * of the [records], whose types the content of the resource decides.
 */
data class LinkDeclaration(
    val definition: TypeDefinitionId,
    val field: String,
    val outputs: List<OutputDeclaration>,
    val records: List<TypeTemplate> = emptyList(),
)

/** The [field] of every resource of [definition] and its subtypes. */
data class LinkField(
    val definition: TypeDefinitionId,
    val field: String,
)

/**
 * The changes in the field [changes] of every resource of [definition] and its subtypes, whose top level `let`s go along
 * each of its links other than those in the field [except].
 */
data class KeepDeclaration(
    val definition: TypeDefinitionId,
    val changes: String,
    val except: String,
)

/** An input called [name] of [type] that every resource of [definition] and its subtypes has. */
data class InputDeclaration(
    val definition: TypeDefinitionId,
    val name: String,
    val type: TypeUse,
)

/**
 * What the loaded extensions say about chains: the [relations] whose links lead one on, the types whose resources can
 * begin one ([beginnings]), what the [links] of a type give the entries after them, which links follow only once
 * the changes of the entry are decided ([afterChanges]), which fields list the [inputs] every link into a resource fills in,
 * which inputs all resources of a type have because what runs them [needs] those, and what the changes of an entry [keep] for
 * the entries after it.
 */
data class ChainDeclarations(
    val relations: Set<RelationId>,
    val beginnings: Set<TypeDefinitionId>,
    val links: List<LinkDeclaration>,
    val afterChanges: Set<LinkField> = emptySet(),
    val inputs: Set<LinkField> = emptySet(),
    val needs: Set<InputDeclaration> = emptySet(),
    val keep: Set<KeepDeclaration> = emptySet(),
) {
    companion object {
        val NONE = ChainDeclarations(emptySet(), emptySet(), emptyList())
    }
}

/** What an editor needs of these to show what each link into a resource fills in, where [types] are the published ones. */
internal fun ChainDeclarations.publishedInputs(types: List<PublishedType>): ChainInputs {
    val filled = StandardTypes.list.template(listOf(FilledInputDefinition.id.template()))
    return ChainInputs(
        lists = inputs.map { ChainField(definition = it.definition, field = it.field) },
        fixed = needs.map { ChainInput(definition = it.definition, name = it.name, type = it.type) },
        links =
            // An override fills in the keys of its variable the same way, but such a resource is no link.
            types.filter { it.searchKey == null }.mapNotNull { type ->
                type.effectiveFields.firstOrNull { it.type == filled }?.let { ChainField(definition = type.definition.id, field = it.key) }
            },
        value = InputValueDefinition.id,
    )
}

/** Joins what each provider says about chains, given the types [declared] by any artifact. */
internal class ChainCollection(
    private val declared: Map<TypeDefinitionId, List<OwnedTypeDeclaration>>,
) {
    private val relations = linkedSetOf<RelationId>()
    private val beginnings = mutableListOf<Pair<OwnedDynamic, TypeDefinitionId>>()
    private val links = mutableListOf<Pair<OwnedDynamic, LinkDeclaration>>()
    private val afterChanges = mutableListOf<Pair<OwnedDynamic, LinkField>>()
    private val inputs = mutableListOf<Pair<OwnedDynamic, LinkField>>()
    private val needs = linkedSetOf<InputDeclaration>()
    private val keep = mutableListOf<Pair<OwnedDynamic, KeepDeclaration>>()

    fun add(
        owned: OwnedDynamic,
        said: ChainDeclarations,
    ) {
        relations += said.relations
        said.beginnings.forEach { beginnings += owned to it }
        said.links.forEach { links += owned to it }
        said.afterChanges.forEach { afterChanges += owned to it }
        said.inputs.forEach { inputs += owned to it }
        said.keep.forEach { keep += owned to it }
        // A handler runs an entry of any extension, so what it needs is not only for the artifact of that entry to say.
        needs += said.needs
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
            afterChanges.filter { (owned, links) -> owned.owns(links.definition) }.mapTo(linkedSetOf()) { (_, refusal) -> refusal },
            inputs.filter { (owned, input) -> owned.owns(input.definition) }.mapTo(linkedSetOf()) { (_, input) -> input },
            needs.toSet(),
            keep.filter { (owned, kept) -> owned.owns(kept.definition) }.mapTo(linkedSetOf()) { (_, kept) -> kept },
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

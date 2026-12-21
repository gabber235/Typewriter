package com.typewritermc.discovery

import com.typewritermc.configuration.field
import com.typewritermc.types.catalog.of
import skirout.editor.v1.diagnostic.DeclarationDiagnostic
import skirout.editor.v1.diagnostic.DeclarationOrigin
import skirout.editor.v1.type_catalog.DeclarationOwner
import skirout.editor.v1.type_catalog.FieldDefault
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.FieldPatternSegment
import skirout.editor.v1.type_catalog.RelativeFieldPattern
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.TypeDefinition

/** Resolve once per declared field. Every host reads the resulting definition, including the original supplier. */
internal class FieldDefaults(
    definitions: Collection<TypeDefinition>,
    contributions: List<CollectedOwnedConfiguration>,
) {
    private val fields =
        definitions
            .flatMap { (it.representation as? RepresentationTemplate.RecordWrapper)?.value?.fields.orEmpty() }
            .associateBy { it.owner }

    private class Source(
        val owner: FieldOwner,
        val origin: DeclarationOwner,
        val fallback: FieldDefault? = null,
        val initialize: (() -> Any?)? = null,
    )

    private val declared =
        contributions
            .flatMap { contribution ->
                val origin = contribution.owned.origin.owner

                fun owner(name: String) = FieldOwner(definition = contribution.owned.target, name = name)
                contribution.configuration.defaults.map { (name, value) ->
                    val field = owner(name)
                    Source(field, origin, fallback = FieldDefault(owner = field, origin = origin, value = value))
                } +
                    contribution.configuration.initializers.map { (name, create) ->
                        Source(owner(name), origin, initialize = create)
                    }
            }.groupBy(Source::owner)

    private val problems = mutableListOf<DeclarationDiagnostic>()
    val diagnostics: List<DeclarationDiagnostic> get() = problems
    private val resolved: Map<FieldOwner, Source?>
    val initializers: Map<FieldOwner, () -> Any?>

    init {
        declared.forEach { (owner, values) ->
            if (owner !in fields) {
                reject(owner, "unknown_default_field", values)
            } else if (values.size > 1) {
                reject(owner, "duplicate_field_default", values)
            }
        }
        resolved = fields.keys.associateWith(::resolve)
        initializers = resolved.mapNotNull { (owner, source) -> source?.initialize?.let { owner to it } }.toMap()
    }

    private fun reject(
        owner: FieldOwner,
        code: String,
        candidates: List<Source>,
    ) {
        problems +=
            DeclarationDiagnostic.of(
                affected = owner.definition,
                code = code,
                origins = candidates.map { DeclarationOrigin(owner = it.origin) },
                field = RelativeFieldPattern(segments = listOf(FieldPatternSegment.field(owner.name))),
            )
    }

    /** Follow explicit overrides. A diamond can reach one declaration through several parents. */
    private fun ancestors(owner: FieldOwner): Set<FieldOwner> {
        val found = mutableSetOf<FieldOwner>()
        val pending = ArrayDeque(fields[owner]?.overrides.orEmpty())
        while (pending.isNotEmpty()) {
            val parent = pending.removeFirst()
            if (found.add(parent)) pending.addAll(fields[parent]?.overrides.orEmpty())
        }
        return found
    }

    private fun resolve(owner: FieldOwner): Source? {
        declared[owner]?.let { return it.singleOrNull() }
        val candidates = ancestors(owner).filter { it in declared }
        val masked = candidates.flatMapTo(mutableSetOf(), ::ancestors)
        val winners = candidates.filterNot(masked::contains).mapNotNull { declared[it]?.singleOrNull() }
        if (winners.size > 1) reject(owner, "ambiguous_field_default", winners)
        return winners.singleOrNull()
    }

    fun apply(definition: TypeDefinition): TypeDefinition {
        val record = (definition.representation as? RepresentationTemplate.RecordWrapper)?.value ?: return definition
        val applied = record.fields.map { field -> field.copy(fallback = resolved[field.owner]?.fallback) }
        return definition.copy(representation = RepresentationTemplate.RecordWrapper(record.copy(fields = applied)))
    }
}

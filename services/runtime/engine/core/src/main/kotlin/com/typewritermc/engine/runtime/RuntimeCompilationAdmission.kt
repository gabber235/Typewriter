package com.typewritermc.engine.runtime

import com.typewritermc.authoring.descendants
import com.typewritermc.engine.dataValue
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.namesFieldKey
import com.typewritermc.types.catalog.referencedDefinitions
import com.typewritermc.types.catalog.runtimeDefinitions
import com.typewritermc.types.ownsResources
import com.typewritermc.types.relation
import com.typewritermc.types.use
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.compiled_content.RuntimeCompilationFacts
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse

internal fun RuntimeCompilationFacts.requireAccepted(
    checked: CheckedCatalog,
    relations: Collection<RelationContract>,
) {
    val named = types.flatMap { it.referencedDefinitions() } + resources.flatMap { it.actualType.use.referencedDefinitions() }
    require(named.none { it.namesFieldKey() }) { "Compiled content names a field key; the compiler expands them." }
    val expectedTypes = checked.runtimeDefinitions(storedTypes()).associateBy { type -> type.id }
    require(types.size == types.map { type -> type.id }.toSet().size) {
        "Compiled runtime facts contain duplicate type declarations."
    }
    require(types.associateBy { type -> type.id } == expectedTypes) {
        "Compiled runtime type facts do not equal the accepted declaration closure."
    }

    requireRelationsCovered()

    types.forEach { compiled ->
        val accepted = checked.declaration(compiled.id)
        require(accepted is Resolution.Ready && accepted.value == compiled) {
            "Compiled type meaning differs from the accepted runtime catalog: ${compiled.id}."
        }
    }
    val acceptedRelations = relations.associateBy(RelationContract::id)
    this.relations.forEach { fact ->
        val accepted =
            requireNotNull(acceptedRelations[fact.relation]) {
                "Compiled relation is unavailable in the runtime catalog: ${fact.relation.value}."
            }
        require(fact.ownsResources == accepted.ownsResources) {
            "Compiled relation ownership differs from the accepted runtime catalog."
        }
    }
    resources.forEach { resource ->
        require(checked.resolve(resource.actualType.use) is Resolution.Ready) {
            "Compiled resource type is unavailable in the accepted runtime catalog."
        }
    }
}

/** Every type the resources and the values inside them are stored with. */
internal fun RuntimeCompilationFacts.storedTypes(): List<TypeUse> =
    resources.flatMap { resource ->
        sequenceOf(resource.actualType.use) +
            resource.dataValue.descendants().mapNotNull { located -> (located.value as? DataValue.NamedWrapper)?.actualType?.use }
    }

/** Checks that these facts describe exactly the relations their edges use, each once. */
internal fun RuntimeCompilationFacts.requireRelationsCovered() {
    val described = relations.map { fact -> fact.relation }
    require(described.size == described.toSet().size) {
        "Compiled runtime facts contain duplicate relations."
    }
    require(described.toSet() == edges.mapTo(hashSetOf()) { edge -> edge.relation }) {
        "Compiled relation facts do not cover the incident runtime relations."
    }
}

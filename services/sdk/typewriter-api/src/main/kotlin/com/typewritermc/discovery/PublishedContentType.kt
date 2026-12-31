package com.typewritermc.discovery

import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.toWire
import skirout.editor.v1.catalog.DeclarationStatus
import skirout.editor.v1.catalog.PublishedType
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId

/**
 * [definition], which a resource declares or computes, as an editor reads a type of the code catalog. No source names or
 * describes it, so it gets the name of its case or a plain one, and no extension or configuration rule belongs to it.
 */
fun CheckedCatalog.publishedContentType(definition: TypeDefinition): PublishedType {
    val family = linkedMapOf(definition.id to definition)
    addParents(definition, family)
    return PublishedType(
        definition = definition,
        status = DeclarationStatus.READY,
        effectiveFields = definition.effectiveFields(family, recipes = emptyList()),
        ancestorTemplates = definition.transitiveAncestors(family),
        display = definition.id.derivedDisplay().toWire(),
        searchKey = null,
        placementField = null,
        name = definition.id.derivedName(),
        extension = "",
    )
}

/** Adds every ancestor of [definition] that this catalog declares to [family]. */
private fun CheckedCatalog.addParents(
    definition: TypeDefinition,
    family: MutableMap<TypeDefinitionId, TypeDefinition>,
) {
    for (parent in definition.parents) {
        if (parent.definition in family) continue
        val declared = (declaration(parent.definition) as? Resolution.Ready)?.value ?: continue
        family[parent.definition] = declared
        addParents(declared, family)
    }
}

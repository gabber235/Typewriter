package com.typewritermc.realm.authoring

import com.typewritermc.discovery.publishedContentType
import com.typewritermc.realm.formula.message
import com.typewritermc.types.catalog.DerivedTarget
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.Unavailability
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.derivedKey
import com.typewritermc.types.catalog.referencedDefinitions
import com.typewritermc.types.catalog.unavailability
import com.typewritermc.types.use
import skirout.editor.v1.content_types.ContentTypeMeaning
import skirout.editor.v1.content_types.ResolvedContentType
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What every content type means that [resources] compute, declare or name in what they hold, and every content type those
 * lead to, each once.
 */
context(reads: RealmReads)
internal fun contentTypeMeanings(resources: List<ResourceId>): List<ResolvedContentType> {
    val authored = tracked()
    val meanings = linkedMapOf<TypeDefinitionId, ContentTypeMeaning>()
    val pending = ArrayDeque(resources.flatMap { authored.namedTypes(it) })
    while (pending.isNotEmpty()) {
        val id = pending.removeFirst()
        if (id.contentOwner() == null || id in meanings) continue
        val meaning = authored.meaningOf(id)
        meanings[id] = meaning
        pending += meaning.leadsTo()
    }
    return meanings.map { (id, meaning) -> ResolvedContentType(id = id, meaning = meaning) }
}

/** The types [resource] names: its own arguments, the computed ones too, those it declares and those its values hold. */
private fun CapturedAuthoringReads.namedTypes(resource: ResourceId): Set<TypeDefinitionId> {
    val record = record(resource) ?: return emptySet()
    val arguments = typeArguments(resource).orEmpty().filterNotNull()
    return arguments.flatMapTo(linkedSetOf()) { it.referencedDefinitions() } + record.types.map { it.id } + record.referencedDefinitions()
}

context(reads: RealmReads)
private fun CapturedAuthoringReads.meaningOf(id: TypeDefinitionId): ContentTypeMeaning {
    val catalog = typeCatalog
    catalog.unavailability(id)?.let { why ->
        val owner = (why as? Unavailability.Computed)?.at?.owner ?: checkNotNull(id.contentOwner())
        return ContentTypeMeaning.createUnavailable(code = why.code, message = why.message(id), at = owner)
    }
    val expanded = catalog.expand(id.use())
    if (expanded != id.use()) return ContentTypeMeaning.SameAsWrapper(expanded)
    id.awaited()?.let { return ContentTypeMeaning.WaitsForWrapper(it) }
    val declared = catalog.declaration(id)
    check(declared is Resolution.Ready) { "The type $id is available but not declared: $declared" }
    return ContentTypeMeaning.DeclaredWrapper(catalog.publishedContentType(declared.value))
}

/** The value the bind that computes this type still waits for, or null when it decided the type or no bind computes it. */
context(reads: RealmReads)
private fun TypeDefinitionId.awaited(): ValueLocation? {
    val key = derivedKey() ?: return null
    val owner = contentOwner() ?: return null
    return (reads.read(DerivedTypeOf(owner, key)) as? DerivedTarget.Declared)?.waitsFor
}

/** The types this meaning is written with. */
private fun ContentTypeMeaning.leadsTo(): Set<TypeDefinitionId> =
    when (this) {
        is ContentTypeMeaning.DeclaredWrapper -> value.definition.referencedDefinitions()
        is ContentTypeMeaning.SameAsWrapper -> value.referencedDefinitions()
        else -> emptySet()
    }

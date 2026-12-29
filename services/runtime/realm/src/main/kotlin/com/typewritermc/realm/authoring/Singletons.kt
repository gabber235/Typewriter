package com.typewritermc.realm.authoring

import com.typewritermc.authoring.RealmRootDefinition
import com.typewritermc.authoring.RealmSectionDefinition
import com.typewritermc.formula.graph.IndexTable
import com.typewritermc.formula.graph.Table
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.formula.values.ValueShape
import com.typewritermc.game.GameValueDefinition
import com.typewritermc.types.catalog.CheckedCatalog
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** Resources filed by the singleton they are: the realm root, a concrete section type or a concrete value of the game. */
internal data object Singletons : IndexTable<RealmEnvironment, ValueLocation, ValueShape, TypeDefinitionId, ResourceId> {
    override val source: Table<RealmEnvironment, ValueLocation, ValueShape> = RecordValues

    override fun path(key: TypeDefinitionId): List<Any> = listOf(key)

    context(reads: RealmReads)
    override fun entries(
        key: ValueLocation,
        row: ValueShape,
    ): Map<TypeDefinitionId, ResourceId> {
        val root = row as? ValueShape.Root ?: return emptyMap()
        if (key.path.segments.isNotEmpty()) return emptyMap()
        return singletonKey(root.configuration.definition, codeCatalog.checked)?.let { mapOf(it to key.resource) }.orEmpty()
    }
}

/** The singleton a resource of [type] is: the realm root, a concrete section type, a concrete value of the game, or none. */
internal fun singletonKey(
    type: TypeDefinitionId,
    catalog: CheckedCatalog,
): TypeDefinitionId? =
    when {
        type == RealmRootDefinition.id || catalog.isNominalSubtype(type, RealmRootDefinition.id) -> RealmRootDefinition.id
        catalog.isNominalSubtype(type, RealmSectionDefinition.id) || catalog.isNominalSubtype(type, GameValueDefinition.id) -> type
        else -> null
    }

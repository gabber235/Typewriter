package com.typewritermc.formula.execution

import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId

/**
 * [authored] for published resources. A publication writes every argument of a resource's type, the ones its binds
 * computed included, so that type is read as written: no bind runs again, and none of the arguments was a choice.
 */
class PublishedCatalog(
    private val authored: CheckedCatalog,
) : CheckedCatalog by authored {
    override fun typeOf(
        owner: ResourceId,
        selection: TypeSelection,
    ): Resolution<ResourceType> = authoredTypeOf(selection)

    override fun authoredTypeOf(selection: TypeSelection): Resolution<ResourceType> {
        val type = NamedTypeUse(definition = selection.definition, arguments = selection.arguments.map { it.type })
        return when (val resolved = authored.resolve(type.use)) {
            is Resolution.Invalid -> resolved
            is Resolution.Ready -> Resolution.Ready(ResourceType.Complete(resolved.value))
        }
    }

    override fun typeArguments(
        owner: ResourceId,
        selection: TypeSelection,
    ): Resolution<List<TypeUse?>> = Resolution.Ready(selection.arguments.map { it.type })
}

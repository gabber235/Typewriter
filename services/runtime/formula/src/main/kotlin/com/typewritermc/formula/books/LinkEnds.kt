package com.typewritermc.formula.books

import com.typewritermc.authoring.field
import com.typewritermc.library.BookUse
import com.typewritermc.library.BookUseDefinition
import com.typewritermc.library.Inlet
import com.typewritermc.library.InletDefinition
import com.typewritermc.library.OutletDefinition
import com.typewritermc.library.Point
import com.typewritermc.library.ReplacedInput
import com.typewritermc.library.ReplacedInputDefinition
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.field
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId

/** What a link leads to once every inlet on its way is followed. */
sealed interface LinkEnd {
    /** The resource [id], which the link is judged by. */
    data class At(
        val id: ResourceId,
        val record: AuthoringRecord,
    ) : LinkEnd

    /** The outlet [id]. What is behind it differs per use, so no type of its own decides which links fit. */
    data class Out(
        val id: ResourceId,
    ) : LinkEnd

    /** Nowhere, for the reason that [code] names. */
    data class Broken(
        val code: String,
    ) : LinkEnd
}

/** What [target] leads to. [record] reads a resource, and [field] a link that one stores in a field of its own. */
fun CheckedCatalog.endOf(
    target: LinkTarget,
    record: (ResourceId) -> AuthoringRecord?,
    field: (ResourceId, String) -> LinkTarget? = { id, name -> record(id)?.linkIn(name) },
): LinkEnd {
    var at = target
    val passed = hashSetOf<ResourceId>()
    while (true) {
        val holder = record(at.resource) ?: return LinkEnd.Broken("target_resource_missing")
        val inlet =
            at.inlet ?: return if (holder.isA(OutletDefinition.id, this)) LinkEnd.Out(at.resource) else LinkEnd.At(at.resource, holder)
        // Every inlet leads to one thing, so passing the same one again never ends.
        if (!passed.add(inlet)) return LinkEnd.Broken("inlet_circle")
        if (!holder.isA(BookUseDefinition.id, this)) return LinkEnd.Broken("inlet_without_use")
        val point = record(inlet) ?: return LinkEnd.Broken("inlet_missing")
        val book = field(at.resource, BookUse::book.name)?.resource
        if (!point.isA(InletDefinition.id, this) || book == null || field(inlet, Point::book.name)?.resource != book) {
            return LinkEnd.Broken("inlet_of_another_book")
        }
        at = field(inlet, Inlet::leadsTo.name) ?: return LinkEnd.Broken("inlet_leads_nowhere")
    }
}

/** Whether this resource is of [type] or a subtype of it. */
fun AuthoringRecord.isA(
    type: TypeDefinitionId,
    catalog: CheckedCatalog,
): Boolean = configuration.definition == type || catalog.isNominalSubtype(configuration.definition, type)

/** Where the link that this resource stores in its field [name] leads, or null without one. */
fun AuthoringRecord.linkIn(name: String): LinkTarget? = (field(name)?.unwrapNamed() as? DataValue.LinkWrapper)?.value?.target

/** One [ReplacedInput] of an inlet as it is stored. */
data class LostInput(
    val was: String,
    val name: String,
    val type: TypeUse,
    val now: String?,
) {
    fun stored(): DataValue =
        DataValue.named(
            ReplacedInputDefinition.id.namedUse(),
            DataValue.record(
                ReplacedInput::was.name to DataValue.StringValueWrapper(was),
                ReplacedInput::name.name to DataValue.StringValueWrapper(name),
                ReplacedInput::type.name to DataValue.TypeUseWrapper(type),
                ReplacedInput::now.name to (now?.let(DataValue::StringValueWrapper) ?: DataValue.NULL),
            ),
        )
}

/** Every input that links into this inlet can still fill in though it is gone. */
fun AuthoringRecord.lostInputs(): List<LostInput> =
    (field(Inlet::replaced.name)?.unwrapNamed() as? DataValue.ListValueWrapper)
        ?.value
        ?.items
        .orEmpty()
        .mapNotNull { item ->
            val fields = (item.value.unwrapNamed() as? DataValue.RecordWrapper)?.value

            fun text(name: String) = (fields?.field(name) as? DataValue.StringValueWrapper)?.value
            val was = text(ReplacedInput::was.name)
            val name = text(ReplacedInput::name.name)
            val type = (fields?.field(ReplacedInput::type.name) as? DataValue.TypeUseWrapper)?.value
            if (was == null || name == null || type == null) null else LostInput(was, name, type, text(ReplacedInput::now.name))
        }

/** The input that took the place of each one that is gone, for those that something took the place of. */
fun AuthoringRecord.replacedInputs(): Map<String, String> = lostInputs().mapNotNull { input -> input.now?.let { input.was to it } }.toMap()

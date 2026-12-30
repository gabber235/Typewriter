package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.append
import com.typewritermc.authoring.edit.toDataValue
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.formula.InputValue
import com.typewritermc.formula.InputValueDefinition
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.formula.chain.DeclaredChains
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.chain.filledIn
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.NameMeaning
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.syntax.writtenName
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.checked
import com.typewritermc.library.InletDefinition
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.fieldsOf
import com.typewritermc.realm.authoring.filledListOf
import com.typewritermc.realm.authoring.replacedInputs
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.function
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.use
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The values each link of [drawn] gets for the inputs it leaves empty: what the entry it starts from already reads under
 * the name of the input, when that fits it. A creator sees them on the link and changes them like any other. It reads the
 * fork at [proposed], made only when a new link leads to an entry that has inputs, and counts that on [work].
 */
internal fun AuthoringViewStore.fillingIntents(
    proposed: AuthoringView,
    drawn: Collection<LinkProjection>,
    work: GraphWork,
): List<EditIntent> {
    val declared = DeclaredChains(proposed.catalog.extensions.chains, proposed.catalog.checked)
    val asking =
        drawn.filter { link ->
            val target = proposed.resources[link.asking]
            val definition = target?.configuration?.definition
            link.contract in proposed.catalog.extensions.chains.relations &&
                definition != null &&
                (definition == InletDefinition.id || declared.inputs(definition, target.fields).isNotEmpty())
        }
    if (asking.isEmpty()) return emptyList()
    val after = forkAt(proposed).pin(work)
    return asking.flatMap { with(after) { filling(it, proposed) } }
}

context(reads: RealmReads)
private fun filling(
    link: LinkProjection,
    proposed: AuthoringView,
): List<EditIntent> {
    val record = link.linkRecord(proposed) ?: return emptyList()
    val current = tracked().replacedInputs(link)
    val filled = record.filled.mapTo(hashSetOf()) { current(it) }
    return reads.read(InputsOf(link.asking)).filter { it.key !in filled }.mapNotNull { input ->
        record.filling(input, listOf(writtenName(input.name)), proposed) { checked ->
            checked.problems.isEmpty() && checked.names.singleOrNull()?.meaning is NameMeaning.Output
        }
    }
}

/** What asks this link for inputs: the inlet it goes through, or else what it leads to. */
internal val LinkProjection.asking: ResourceId get() = inlet ?: second

/** The record [at] which one link sits beside its [list] of what it fills in, where that already has the inputs [filled]. */
internal class LinkRecord(
    val at: ValueLocation,
    private val list: String,
    val filled: Set<String>,
) {
    /** What fills in [input] with the first of [texts] that [fits] it as this link would read it, or null when none does. */
    context(reads: RealmReads)
    fun filling(
        input: DeclaredOutput,
        texts: List<String>,
        proposed: AuthoringView,
        fits: (CheckedFormula) -> Boolean,
    ): EditIntent? {
        val use = InputValueDefinition.id.namedUse(listOf(input.type))
        val held =
            proposed.catalog.checked
                .fieldsOf(use.use)[InputValue<*>::value.name]
                ?.named ?: return null
        val expected = held.arguments.firstNotNullOfOrNull { it.function } ?: return null
        val item = ItemId(value = input.key)
        val inputs = at.append(ValuePath.root.field(list))
        val holder = inputs.append(ValuePath.root.item(item).field(InputValue<*>::value.name))
        val formula =
            texts.firstNotNullOfOrNull { text ->
                val site = FormulaSite(holder.append(ValuePath.root.field(FORMULA)), StoredFormula(text), expected, holder, body = false)
                site.boundAs(text, kept = null).takeIf { fits(site.checked(site.at, it)) }
            } ?: return null
        val value =
            DataValue.record(
                InputValue<*>::input.name to DataValue.StringValueWrapper(input.key),
                InputValue<*>::value.name to
                    DataValue.named(
                        VarComputedDefinition.id.namedUse(held.arguments),
                        DataValue.record(FORMULA to formula.toDataValue(proposed.catalog, at.resource)),
                    ),
            )
        return EditIntent.createInsert(at = inputs, after = null, item = ListItem(id = item, value = DataValue.named(use, value)))
    }
}

/** Where this link of [proposed] is stored with what it fills in, or null when it fills in nothing. */
context(reads: RealmReads)
internal fun LinkProjection.linkRecord(proposed: AuthoringView): LinkRecord? {
    val stored = firstLocation ?: return null
    val at = ValueLocation.of(first, ValuePath(segments = stored.segments.dropLast(1)))
    val record = (tracked().authoredValue(at) as? Availability.Available)?.value ?: return null
    val list = proposed.catalog.checked.filledListOf(record) ?: return null
    return LinkRecord(at, list, record.filledIn().mapTo(hashSetOf()) { it.input })
}

private const val FORMULA = "formula"

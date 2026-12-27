package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.append
import com.typewritermc.authoring.edit.toDataValue
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.formula.FilledInputDefinition
import com.typewritermc.formula.InputValue
import com.typewritermc.formula.InputValueDefinition
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.formula.chain.DeclaredChains
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.chain.filledIn
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.syntax.writtenName
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.checked
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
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
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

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
            val target = proposed.resources[link.second]
            val definition = target?.configuration?.definition
            link.contract in proposed.catalog.extensions.chains.relations &&
                definition != null &&
                declared.inputs(definition, target.fields).isNotEmpty()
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
    val stored = link.firstLocation ?: return emptyList()
    val at = ValueLocation.of(link.first, ValuePath(segments = stored.segments.dropLast(1)))
    val record = (tracked().authoredValue(at) as? Availability.Available)?.value ?: return emptyList()
    val list = proposed.catalog.checked.filledListOf(record) ?: return emptyList()
    val filled = record.filledIn().mapTo(hashSetOf()) { it.input }
    return reads.read(InputsOf(link.second)).filter { it.key !in filled }.mapNotNull { input ->
        val item = ItemId(value = input.key)
        val value = sameNamed(input, at.append(ValuePath.root.field(list).item(item)), proposed) ?: return@mapNotNull null
        EditIntent.createInsert(at = at.append(ValuePath.root.field(list)), after = null, item = ListItem(id = item, value = value))
    }
}

/** What fills in [input] with the value of its own name, stored [at] an item of the link, or null when nothing the chain has fits. */
context(reads: RealmReads)
private fun sameNamed(
    input: DeclaredOutput,
    at: ValueLocation,
    proposed: AuthoringView,
): DataValue? {
    val use = InputValueDefinition.id.namedUse(listOf(input.type))
    val held =
        proposed.catalog.checked
            .fieldsOf(use.use)[InputValue<*>::value.name]
            ?.named ?: return null
    val expected = held.arguments.firstNotNullOfOrNull { it.function } ?: return null
    val written = StoredFormula(writtenName(input.name))
    val holder = at.append(ValuePath.root.field(InputValue<*>::value.name))
    val site = FormulaSite(holder.append(ValuePath.root.field(FORMULA)), written, expected, holder, body = false)
    val bound = site.boundAs(written.source, kept = null)
    val fits = bound.references.singleOrNull()?.output != null && site.checked(site.at, bound).problems.isEmpty()
    if (!fits) return null
    val formula = DataValue.record(FORMULA to bound.toDataValue(proposed.catalog, at.resource))
    return DataValue.named(
        use,
        DataValue.record(
            InputValue<*>::input.name to DataValue.StringValueWrapper(input.key),
            InputValue<*>::value.name to DataValue.named(VarComputedDefinition.id.namedUse(held.arguments), formula),
        ),
    )
}

/** The field of the link stored as [record] that lists what it fills in, or null when a link of its type fills in nothing. */
private fun CheckedCatalog.filledListOf(record: DataValue): String? {
    val type = (record as? DataValue.NamedWrapper)?.value?.actualType ?: return null
    val list = StandardTypes.list.namedUse(listOf(FilledInputDefinition.id.use())).use
    return fieldsOf(type.use).entries.firstOrNull { it.value == list }?.key
}

private fun CheckedCatalog.fieldsOf(type: TypeUse): Map<String, TypeUse> =
    (resolve(type) as? Resolution.Ready)
        ?.value
        ?.schema
        ?.fields
        .orEmpty()
        .associate { it.key to it.type }

private const val FORMULA = "formula"

package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.formula.books.LostInput
import com.typewritermc.formula.books.endOf
import com.typewritermc.formula.books.linkIn
import com.typewritermc.formula.books.lostInputs
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.values.fieldType
import com.typewritermc.library.BookPoints
import com.typewritermc.library.Inlet
import com.typewritermc.library.InletDefinition
import com.typewritermc.library.InletTargets
import com.typewritermc.library.Outlet
import com.typewritermc.library.OutletDefinition
import com.typewritermc.library.ReplacedInputDefinition
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.LinkJudgements
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.field
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.use
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What the links that an edit has [drawn] and [removed] say about the inlets and outlets they touch. The first link into an
 * outlet decides what each use can connect there, until the last one is gone. An inlet led to something else keeps what
 * links fill in, for each input that is there again with the same name and type, however long that takes. That includes what
 * the inlets it led through until now stood in for, since a link no longer passes those.
 */
internal fun AuthoringViewStore.pointIntents(
    saved: AuthoringView,
    proposed: AuthoringView,
    drawn: Collection<LinkProjection>,
    removed: Collection<LinkProjection>,
    work: GraphWork,
): List<EditIntent> {
    val led = (drawn + removed).filter { it.contract == InletTargets.id && it.first in saved.resources }.map { it.first }.distinct()
    val into =
        (drawn + removed)
            .filter { it.leadsIntoField && proposed.resources[it.second]?.configuration?.definition == OutletDefinition.id }
            .map { it.second }
            .distinct()
            .associateWith { outlet -> drawn.filter { it.second == outlet && it.leadsIntoField } }
    if (led.isEmpty() && into.isEmpty()) return emptyList()
    val before = if (led.isEmpty()) emptyMap() else pin(work).use { pinned -> led.associateWith { pinned.reads.read(InputsOf(it)) } }
    val after = forkAt(proposed).pin(work)
    return with(after) {
        led.mapNotNull { replacing(it, before.getValue(it), saved.replacedBehind(it), proposed) } +
            into.mapNotNull { (outlet, links) -> connecting(outlet, links, proposed) }
    }
}

/** Whether something connects through this link, so not where a book lists its outlets or an inlet says what it leads to. */
private val LinkProjection.leadsIntoField: Boolean
    get() = inlet == null && firstLocation != null && contract != InletTargets.id && contract != BookPoints.id

context(reads: RealmReads)
private fun replacing(
    inlet: ResourceId,
    before: Set<DeclaredOutput>,
    behind: List<LostInput>,
    proposed: AuthoringView,
): EditIntent? {
    val now = reads.read(InputsOf(inlet))
    val kept = now.mapTo(hashSetOf()) { it.key }
    val record = proposed.resources[inlet]?.takeIf { it.configuration.definition == InletDefinition.id } ?: return null
    val stored = record.lostInputs()
    val gone = before.associateBy { it.key }
    val passed = behind.associateBy { it.was }
    // What the inlets behind stood in for is followed here from now on.
    val noted = stored.map { input -> passed[input.now]?.let { input.copy(now = it.now) } ?: input }
    val own = noted.mapTo(hashSetOf()) { it.was }
    val all = noted + behind.filter { it.was !in own }
    val known = all.mapTo(hashSetOf()) { it.was }
    val lost =
        // What a link fills in is by now what it was replaced with, so that says what it is called.
        all.map { input -> gone[input.now]?.let { input.copy(name = it.name, type = it.type) } ?: input } +
            before.filter { it.key !in known }.map { LostInput(it.key, it.name, it.type, now = null) }
    val replaced =
        lost
            // An input that is back stands for itself again.
            .filter { it.was !in kept }
            .map { input -> input.copy(now = now.firstOrNull { it.name == input.name && it.type == input.type }?.key) }
    if (replaced == stored) return null
    val items = replaced.map { ListItem(id = ItemId(value = it.was), value = it.stored()) }
    val list = StandardTypes.list.namedUse(listOf(ReplacedInputDefinition.id.use()))
    return EditIntent.createSetValue(
        at = ValueLocation.of(inlet).field(Inlet::replaced.name),
        value = DataValue.named(list, DataValue.listValue(items)),
    )
}

/** Every input that the inlets behind [inlet] stand in for, in the end with what a link through all of them fills in. */
private fun AuthoringView.replacedBehind(inlet: ResourceId): List<LostInput> {
    val first = resources[inlet]?.linkIn(Inlet::leadsTo.name) ?: return emptyList()
    val passed = linkedSetOf<ResourceId>()
    catalog.checked.endOf(first, record = { id -> resources[id]?.also { passed += id } })
    val inlets = passed.mapNotNull { resources[it] }.filter { it.configuration.definition == InletDefinition.id }
    return inlets.fold(emptyList()) { nearer, next ->
        val replaced = next.lostInputs().associateBy { it.was }
        val followed = nearer.map { input -> replaced[input.now]?.let { input.copy(now = it.now) } ?: input }
        val known = followed.mapTo(hashSetOf()) { it.was }
        followed + replaced.values.filter { it.was !in known }
    }
}

context(reads: RealmReads)
private fun connecting(
    outlet: ResourceId,
    drawn: List<LinkProjection>,
    proposed: AuthoringView,
): EditIntent? {
    val others =
        reads.read(LinkJudgements.rows(listOf(outlet))).values.mapNotNull { it.projection }.filter {
            it.second == outlet && it.leadsIntoField && it !in drawn
        }
    val at = ValueLocation.of(outlet).field(Outlet::connects.name)
    val stored = (tracked().authoredValue(at) as? Availability.Available)?.value
    if (others.isNotEmpty() && stored != null && stored != DataValue.NULL) return null
    if (others.isNotEmpty() && drawn.isEmpty()) return null
    val type = drawn.firstNotNullOfOrNull { it.holdingType(proposed) }
    if (type == null && drawn.isNotEmpty()) return null
    val value = type?.let(DataValue::TypeUseWrapper) ?: DataValue.NULL
    return if (stored == value) null else EditIntent.createSetValue(at = at, value = value)
}

/** The type of the field that holds this link: the whole list of it when it is one of many there. */
context(reads: RealmReads)
private fun LinkProjection.holdingType(proposed: AuthoringView): TypeUse? {
    val stored = firstLocation?.segments ?: return null
    val link = if (linkRecord(proposed) == null) stored else stored.dropLast(1)
    val field = if (link.lastOrNull() is PathSegment.ItemWrapper) link.dropLast(1) else link
    val item = field.indexOfLast { it !is PathSegment.FieldWrapper } + 1
    val type = typeAt(ValueLocation.of(first, ValuePath(segments = field.take(item))), proposed)?.fieldType(field.drop(item))
    return if (type is TypeUse.NullableWrapper) type.value.value else type
}

/** What is at [at], a resource or an item of a collection in it, as what it turned out to be. */
context(reads: RealmReads)
private fun typeAt(
    at: ValueLocation,
    proposed: AuthoringView,
): CheckedType? {
    if (at.path.segments.isEmpty()) {
        val record = proposed.resources[at.resource] ?: return null
        return proposed.catalog.checked.completeTypeOf(at.resource, record.configuration)
    }
    val value = (tracked().authoredValue(at) as? Availability.Available)?.value as? DataValue.NamedWrapper ?: return null
    return (proposed.catalog.checked.resolve(TypeUse.NamedWrapper(value.value.actualType)) as? Resolution.Ready)?.value
}

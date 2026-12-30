package com.typewritermc.realm.authoring

import com.typewritermc.authoring.edit.AuthoringFacts
import com.typewritermc.authoring.edit.actual
import com.typewritermc.authoring.links
import com.typewritermc.authoring.of
import com.typewritermc.formula.chain.FormulaPlace
import com.typewritermc.formula.check.FormulaOutput
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.imprint.EntryTypeId
import com.typewritermc.types.actualType
import com.typewritermc.types.canonicalText
import com.typewritermc.types.named
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unknownVariant
import skirout.editor.v1.checking.ChainOutput
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.checking.MissedOutput
import skirout.editor.v1.checking.ServerAnswer
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.typed_value.PortableValue
import skirout.kernel.v1.resource_id.ResourceId
import skirout.editor.v1.checking.FormulaPlace as WireFormulaPlace

/**
 * What names mean in [view] and which resources sit on a cycle, as the realm's graph answers them. Built only with the
 * [GraphWork] the answers count on, so an answer whose graph work goes uncounted does not compile.
 */
internal class GraphAnswers(
    private val view: AuthoringView,
    private val work: GraphWork,
) {
    /** What [name] means where the formula at [at] looks it up, behind the name of a [book] when there is one. */
    fun meaning(
        at: ValueLocation,
        name: String,
        book: String?,
    ): List<ResourceId>? = view.answers.nameAt(view, at, name, book, work)

    /** Whether [resource] sits on a cycle of [relation]'s links. */
    fun onCycle(
        resource: ResourceId,
        relation: RelationId,
    ): Boolean = view.answers.onCycle(view, resource, relation, work)

    /** What the formulas at [place] of [entry] can read of the entries a chain passes. */
    fun outputs(
        entry: ResourceId,
        place: FormulaPlace,
    ): List<FormulaOutput> = view.answers.outputsAt(view, entry, place, work)

    /** What [outputs] answers, as a check's evidence holds it. */
    fun chain(
        entry: ResourceId,
        place: FormulaPlace,
    ): CheckEvidence = chainEvidence(entry, place, outputs(entry, place))

    /** What each link of [entry] does not bring though an entry further on reads it, as a check's evidence holds it. */
    fun missed(entry: ResourceId): CheckEvidence = missedEvidence(entry, view.answers.missedAlong(view, entry, work))

    /** Why no engine runs entries of [type] in this view, or nothing when one does or nothing is known. */
    fun coverage(type: TypeDefinitionId): List<String> = view.coverage.unrun[EntryTypeId(type.canonicalText)].orEmpty()

    /** What each game server of the realm says about [key], a value of a type servers report, or null while unknown. */
    fun servers(key: PortableValue): List<ServerAnswer>? {
        val type = key.actualType.named?.definition ?: return emptyList()
        return view.answers.reading(view, work) { it.read(ServersOn(type, key.payload)) }
    }

    /** Where the value naming [resource] gives sits, as its hooks export it, or null when naming it gives a reference. */
    fun export(resource: ResourceId): CompiledExport? = view.answers.exportOf(view, resource, work)
}

/**
 * Whether everything a check read still holds here: each fact as these facts have it, and what each name means, which
 * resources sit on a cycle, what chains bring along, which entry types no engine runs and what servers have as
 * [answers] say.
 */
internal fun AuthoringFacts.holds(
    evidence: List<CheckEvidence>,
    answers: GraphAnswers,
): Boolean =
    evidence.all { entry ->
        when (entry) {
            is CheckEvidence.FactWrapper -> actual(entry.value) == entry.value
            is CheckEvidence.ScopeWrapper -> with(entry.value) { answers.meaning(at, name, book) == expected }
            is CheckEvidence.CycleWrapper -> answers.onCycle(entry.value.resource, entry.value.relation) == entry.value.expected
            is CheckEvidence.ChainWrapper -> answers.chain(entry.value.entry, entry.value.place.toFormulaPlace()) == entry
            is CheckEvidence.MissedWrapper -> answers.missed(entry.value.entry) == entry
            is CheckEvidence.CoverageWrapper -> answers.coverage(entry.value.entryType) == entry.value.unrun
            is CheckEvidence.ServersWrapper -> answers.servers(entry.value.key) == entry.value.expected
            else -> unknownVariant(entry)
        }
    }

private fun FormulaPlace.toWire(): WireFormulaPlace =
    when (this) {
        FormulaPlace.Changes -> WireFormulaPlace.CHANGES
        is FormulaPlace.Field -> WireFormulaPlace.FieldWrapper(name.orEmpty())
        is FormulaPlace.Behind -> WireFormulaPlace.OutletWrapper(outlet.toSkir())
    }

private fun WireFormulaPlace.toFormulaPlace(): FormulaPlace =
    when (this) {
        WireFormulaPlace.CHANGES -> FormulaPlace.Changes
        is WireFormulaPlace.FieldWrapper -> FormulaPlace.Field(value.ifEmpty { null })
        is WireFormulaPlace.OutletWrapper -> FormulaPlace.Behind(value.toResourceId())
        else -> unknownVariant(this)
    }

/** What chains bringing [outputs] along to the formulas at [place] of [entry] is as evidence. */
internal fun chainEvidence(
    entry: ResourceId,
    place: FormulaPlace,
    outputs: List<FormulaOutput>,
): CheckEvidence =
    CheckEvidence.createChain(
        entry = entry,
        place = place.toWire(),
        expected =
            outputs.map {
                ChainOutput(
                    producer = it.name.producer.toSkir(),
                    name = it.name.output,
                    type = it.type,
                    always = it.always,
                    others = it.others,
                    called = it.called,
                    covered = it.isCovered,
                    droppedIn =
                        it.loss
                            ?.by
                            .orEmpty()
                            .map { entry -> entry.toSkir() }
                            .sortedBy { entry -> entry.value },
                    dropped = it.loss?.certain == true,
                )
            },
    )

/** The one evidence entry of a check that read what the links of [entry] do not bring as [missed]. */
internal fun missedEvidence(
    entry: ResourceId,
    missed: List<MissedOutput>,
): CheckEvidence = CheckEvidence.createMissed(entry = entry, expected = missed)

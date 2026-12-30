package com.typewritermc.realm.edit

import com.typewritermc.authoring.edit.AuthoringFacts
import com.typewritermc.authoring.edit.requiredExpectations
import com.typewritermc.authoring.edit.toDataValue
import com.typewritermc.authoring.of
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.ParameterDefinition
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.chain.ChainLink
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.chain.JoinedInputs
import com.typewritermc.formula.chain.ValueOrigin
import com.typewritermc.formula.chain.chainLink
import com.typewritermc.formula.check.ChainValue
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.UncertainValue
import com.typewritermc.formula.check.passesOn
import com.typewritermc.formula.check.restating
import com.typewritermc.formula.check.statedOver
import com.typewritermc.formula.check.uncertainValues
import com.typewritermc.formula.syntax.writtenName
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.KeptTypes
import com.typewritermc.formula.values.checked
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.authoring.LinkJudgements
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.realm.formula.InputsOf
import com.typewritermc.realm.formula.OutputNamesOf
import com.typewritermc.realm.formula.asStored
import com.typewritermc.realm.formula.boundAs
import com.typewritermc.realm.formula.inputListsOf
import com.typewritermc.realm.formula.isVariable
import com.typewritermc.realm.formula.joinedInputs
import com.typewritermc.realm.formula.keptNames
import com.typewritermc.realm.formula.keptOf
import com.typewritermc.realm.formula.linkRecord
import com.typewritermc.realm.formula.nameOf
import com.typewritermc.realm.formula.siteHere
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.util.UUID

/**
 * An [edit] that lets a formula have a value for certain that only some ways bring. Each entry of [asked] gets an input
 * called [name] for it, and the formula then reads [text]. A link that has the value fills it in, and one of [waiting] does
 * not, so its creator says what it is there.
 */
internal data class InputFix(
    val name: String,
    val asked: List<ResourceId>,
    val waiting: List<ValueLocation>,
    val text: String,
    val edit: PreparedEdit,
)

/**
 * A fix for each value the formula at [at] reads that only some ways bring once its text is [source], where the saved state
 * holds [saved]. Null when there is no formula there. A value has none when an entry where ways come together cannot ask for
 * inputs, or when no way brings it at all.
 */
internal fun AuthoringView.inputFixes(
    at: ValueLocation,
    source: String,
    saved: StoredFormula?,
): List<InputFix>? {
    val plans =
        read { reads ->
            with(reads) {
                val site = at.siteHere() ?: return@read null
                if (site.computedAtFunction) return@read emptyList()
                site.inputPlans(site.boundAs(source, saved?.let { site.keptOf(it, source) }))
            }
        }
    return plans?.mapNotNull { fix(it) }
}

/** The inputs that give a formula one value for certain, before it is known what the links fill in for them. */
private class InputPlan(
    val site: FormulaSite,
    /** The formula as its creator sees it, with what each of its names means. */
    val shown: StoredFormula,
    val uncertain: UncertainValue,
    val joined: JoinedInputs,
    /** The input of each entry that asks for the value, those that did already among them. */
    val inputs: Map<ResourceId, DeclaredOutput>,
    /** Where each entry that does not ask for it yet lists its inputs. */
    val added: Map<ResourceId, ValueLocation>,
) {
    /** What reading [origin] gives, or null when nothing brings the value from there. */
    fun valueOf(origin: ValueOrigin): ChainValue? =
        when (origin) {
            is ValueOrigin.Producer -> uncertain.value
            is ValueOrigin.Input -> origin.entry.draft.let { ChainValue(OutputName(it.toResourceId(), inputs.getValue(it).key)) }
            is ValueOrigin.Nowhere -> null
        }

    /** What a creator can write for the value from [origin], shortest first. */
    context(reads: RealmReads)
    fun textsOf(origin: ValueOrigin): List<String> {
        fun qualified(
            entry: ResourceId,
            names: List<String>,
        ) = names + names.map { "${writtenName(nameOf(entry))}.$it" }
        return when (origin) {
            is ValueOrigin.Producer -> {
                qualified(
                    uncertain.value.output.producer
                        .toSkir(),
                    uncertain.texts(),
                )
            }

            is ValueOrigin.Input -> {
                origin.entry.draft.let { qualified(it, listOf(writtenName(inputs.getValue(it).name))) }
            }

            is ValueOrigin.Nowhere -> {
                emptyList()
            }
        }
    }
}

/** The ways to write this value of the entry that gives it: the name of its field alone, or after the output that has it. */
private fun UncertainValue.texts(): List<String> {
    val whole = writtenName(output.called)
    val field = value.field?.let(::writtenName) ?: return listOf(whole)
    return listOf(field, "$whole.$field", "$whole?.$field")
}

private val ResourceIdentity<*>.draft: ResourceId get() = resource.toSkir()

/** The resource that stores the links leaving here: the use of a book for what leaves from an outlet of that book. */
private val ResourceIdentity<*>.holder: ResourceId get() = path.segments.lastOrNull()?.let { ResourceId(value = it) } ?: draft

context(reads: RealmReads)
private fun FormulaSite.inputPlans(shown: StoredFormula): List<InputPlan> =
    checked(at, shown).uncertainValues(shown.source).mapNotNull { inputPlan(it, shown) }

context(reads: RealmReads)
private fun FormulaSite.inputPlan(
    uncertain: UncertainValue,
    shown: StoredFormula,
): InputPlan? {
    val value = uncertain.value.output
    val type =
        (if (uncertain.output.isKept) reads.read(KeptTypes(value.producer.toSkir()))[value.output] else uncertain.type) ?: return null
    val asking = { entry: ResourceId ->
        reads.read(InputsOf(entry)).firstOrNull {
            it.name == uncertain.name && tracked().typeCatalog.isReadableAs(type, it.type)
        }
    }
    val joined = joinedInputs(at.resource, value) { asking(it) != null } ?: return null
    if (joined.origin !is ValueOrigin.Input) return null
    val (before, new) =
        joined.asked.keys
            .map { it.draft }
            .partition { asking(it) != null }
    val added =
        new.associateWith { entry ->
            val entryType = tracked().configuredType(entry) ?: return null
            inputListsOf(entry, entryType).keys.firstOrNull() ?: return null
        }
    val name = generateSequence(1) { it + 1 }.map { if (it == 1) uncertain.name else "${uncertain.name}$it" }.first { isFree(it, new) }
    val inputs =
        before.associateWith { checkNotNull(asking(it)) } +
            new.associateWith { DeclaredOutput(name, type, input = UUID.randomUUID().toString()) }
    return InputPlan(this, shown, uncertain, joined, inputs, added)
}

/** Whether an input called [name] would mean nothing else on any of [entries]. */
context(reads: RealmReads)
private fun isFree(
    name: String,
    entries: List<ResourceId>,
): Boolean = entries.none { name in reads.read(OutputNamesOf(it)) || isVariable(it, name) }

/** The whole edit [plan] stands for, or null when it would not leave the formula with the value for certain. */
private fun AuthoringView.fix(plan: InputPlan): InputFix? {
    val asks = plan.added.map { (entry, list) -> asking(list, plan.inputs.getValue(entry)) }
    val (waiting, writes, text) =
        proposing(asks) { _, asked ->
            asked.read { reads ->
                with(reads) {
                    val links = plan.added.keys.flatMap { entry -> plan.filled(entry, asked) }
                    val formula = plan.reading() ?: return@read null
                    val value = formula.toDataValue(asked.catalog, plan.site.at.resource)
                    Triple(
                        links.filter { it.second == null }.map { it.first },
                        links.mapNotNull { it.second } + EditIntent.createSetValue(at = plan.site.at, value = value),
                        formula.source,
                    )
                }
            }
        } ?: return null
    val edit = proposing(asks + writes) { edit, _ -> edit.expecting(plan.added.values, facts) } ?: return null
    val name = plan.inputs.getValue((plan.joined.origin as ValueOrigin.Input).entry.draft).name
    return InputFix(name, plan.added.keys.toList(), waiting, text, edit)
}

/** What [read] makes of the guarded edit of [intents] and the view it leaves, or null when it is refused. */
private fun <T : Any> AuthoringView.proposing(
    intents: List<EditIntent>,
    read: (PreparedEdit, AuthoringView) -> T?,
): T? {
    val edit = PreparedEdit(catalog = catalog.generation, expectations = emptyList(), intents = intents)
    return when (val proposed = propose(edit, GraphOperation.PREVIEW_JUDGE)) {
        is Proposal.Refused -> {
            null
        }

        is Proposal.Accepted -> {
            proposed.view.catalog.use {
                read(edit.copy(expectations = facts.requiredExpectations(edit, proposed.plan)), proposed.view)
            }
        }
    }
}

/** This edit for as long as each of [lists] is as it was read, since another input there can be the one it adds. */
private fun PreparedEdit.expecting(
    lists: Collection<ValueLocation>,
    facts: AuthoringFacts,
): PreparedEdit =
    copy(
        expectations =
            (
                expectations +
                    lists.map {
                        EditExpectation.createValue(at = it, expected = facts.value(it))
                    }
            ).distinct(),
    )

private fun asking(
    list: ValueLocation,
    input: DeclaredOutput,
): EditIntent {
    val value =
        DataValue.record(
            Parameter::name.name to DataValue.StringValueWrapper(input.name),
            Parameter::type.name to DataValue.TypeUseWrapper(input.type),
        )
    val item = ListItem(id = ItemId(value = input.key), value = DataValue.named(ParameterDefinition.id.namedUse(), value))
    return EditIntent.createInsert(at = list, after = null, item = item)
}

/** Where each link into [entry] holds what it fills in, with what fills in the new input there, or null where a creator has to. */
context(reads: RealmReads)
private fun InputPlan.filled(
    entry: ResourceId,
    view: AuthoringView,
): List<Pair<ValueLocation, EditIntent?>> {
    val input = inputs.getValue(entry)
    return joined.asked
        .entries
        .single { it.key.draft == entry }
        .value
        .flatMap { (link, origin) ->
            val value = valueOf(origin)
            occurrencesOf(link).mapNotNull { projection ->
                val record = projection.linkRecord(view)
                val filled =
                    value?.let {
                        record?.filling(input, textsOf(origin), view) { checked -> checked.passesOn(value, link.source.resource) }
                    }
                if (filled == null && value == null && input.mayBeNull) return@mapNotNull null
                (record?.at ?: ValueLocation.of(projection.first)) to filled
            }
        }
}

context(reads: RealmReads)
private fun occurrencesOf(link: ChainLink): List<LinkProjection> =
    reads
        .read(LinkJudgements.rows(listOf(link.source.holder)))
        .values
        .mapNotNull { it.projection }
        .filter { it.chainLink(extensions.chains.relations) == link }

/** The formula of this plan reading the input instead, as an editor states it, or null when no text of it would. */
context(reads: RealmReads)
private fun InputPlan.reading(): StoredFormula? {
    val now = site.at.siteHere() ?: return null
    val before = now.checked(now.at, shown).problems.size
    val wanted = checkNotNull(valueOf(joined.origin))
    return textsOf(joined.origin).map { shown.reading(uncertain.places, it) }.firstOrNull { stated ->
        val kept = checkNotNull(stated.statedOver(shown)).asStored()
        val bound = now.boundAs(stated.source, keptNames(stated.source, listOf(kept)))
        now.checked(now.at, bound).let { it.reads(wanted) && it.problems.size < before && !it.isUncertain(uncertain, bound) }
    }
}

private fun CheckedFormula.reads(value: ChainValue): Boolean = reads.outputs.any { it.name == value.output }

private fun CheckedFormula.isUncertain(
    value: UncertainValue,
    formula: StoredFormula,
): Boolean = uncertainValues(formula.source).any { it.value == value.value }

/** This formula with [text] at each of [places], stating every name it leaves alone. Those of [places] bind anew. */
private fun StoredFormula.reading(
    places: List<UncertainValue.Place>,
    text: String,
): StoredFormula {
    val written = places.filter { it.key == null }.map { it.span }.sortedBy { it.start }
    val kept =
        references
            .filter { it.at.start < it.at.end && it.target != null }
            .filterNot { name -> places.any { if (it.key == null) name.at in it.span else it.key == name.key && it.span == name.at } }
            .map { name ->
                val moved = written.filter { it.end <= name.at.start }.sumOf { text.length - (it.end - it.start) }
                name.copy(at = TextSpan(name.at.start + moved, name.at.end + moved))
            }
    val replaced =
        written.foldRight(source) { span, now -> now.replaceRange(span.start, span.end, text) }
    return StoredFormula(replaced).restating(kept)
}

private operator fun TextSpan.contains(other: TextSpan): Boolean = other.start >= start && other.end <= end

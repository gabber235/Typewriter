package com.typewritermc.formula.execution

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.root
import com.typewritermc.events.KEPT_VALUE
import com.typewritermc.events.VariableOverrideFields
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.InputValue
import com.typewritermc.formula.chain.filled
import com.typewritermc.formula.check.EngineSlot
import com.typewritermc.formula.check.PROTAGONIST_SLOT
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.Evaluate
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.formula.values.FormulasIn
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.asked
import com.typewritermc.formula.values.orThrowDependency
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.KeyValue
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Instant

/** The overrides an engine has, and who each of them can count for. What is stored knows none of them. */
interface EngineOverrides {
    /** The engine that reads. */
    val engine: Engine

    /** The overrides on [variable], from the lowest priority to the highest. */
    fun on(variable: ResourceId): List<ResourceIdentity<*>>

    /** Whether the book of [override] applies to [protagonist]. */
    fun appliesTo(
        override: ResourceIdentity<*>,
        protagonist: Protagonist,
    ): Boolean

    /** Whether [override] hangs under an audience, so it only counts for who is inside. */
    fun isUnderAudience(override: ResourceIdentity<*>): Boolean

    /** Whether one of the audiences [override] hangs under holds [player]. */
    fun holds(
        override: ResourceIdentity<*>,
        player: Protagonist,
    ): Boolean

    /** Whether [override] goes on for the row at [place], for which its During held until just now. */
    fun goesOn(
        override: ResourceIdentity<*>,
        place: Place,
    ): Boolean
}

/** What the overrides [by] make of a value, from the lowest priority to the highest. It can be null. */
class Overridden internal constructor(
    val value: Any?,
    val by: List<com.typewritermc.types.ResourceId> = emptyList(),
)

/** One value of a variable: the one in the row at [place], or that of its [field] when the variable holds a thing. */
class VariablePart internal constructor(
    val variable: com.typewritermc.types.ResourceId,
    val place: Place,
    val type: TypeUse,
    /** Where the value is that it starts with. */
    val default: ValueLocation,
    val field: String = "",
    /** What a formula reads as a key of the variable. */
    internal val keyOf: (VariableKey) -> Any?,
)

/**
 * Works out which overrides are in force for one [part] of a variable and what they make of it. Each formula of an override
 * runs in [environment], so it reads the same moment as whoever asks.
 */
internal class OverrideReader(
    private val overrides: EngineOverrides,
    private val part: VariablePart,
    private val environment: SourceEvaluationEnvironment,
    private val values: ValueReads,
    private val formulas: OverrideFormulas,
) {
    private val declared = values.variableKeys(part.variable)
    private val context by lazy { declared.associate { it.name to part.keyOf(it) } + formulas.engine }

    /** The players among the keys, by the name of their key. */
    private val players: Map<String, Protagonist> =
        declared
            .mapNotNull { key ->
                ((part.place.keys[key.role] as? Owner.One)?.identity as? Protagonist)?.let { key.name to it }
            }.toMap()

    /**
     * What the overrides in force make of [saved], each given what the one below it made, or null when none is in force. One
     * that does not read what is below it never asks for that, so it also counts while that has no answer.
     */
    fun read(saved: () -> Any?): Overridden? {
        val inForce = overrides.on(part.variable.toSkir()).filter { isInForce(it) }.ifEmpty { return null }
        val made =
            inForce.fold(saved) { below, override ->
                {
                    val at = VariableOverrideFields.result.path.of(override)
                    formulas.evaluated(at, context, below).orThrowDependency(at)
                }
            }
        return Overridden(made(), inForce.map { it.resource })
    }

    /** Whether [override] changes this part now. One whose formula has no answer changes nothing. */
    fun isInForce(override: ResourceIdentity<*>): Boolean {
        if (values.overriddenField(override.resource.toSkir()) != part.field) return false
        val protagonist = players[PROTAGONIST_SLOT]
        if (protagonist != null && !overrides.appliesTo(override, protagonist)) return false
        return isAbout(override) && (formulas.isDuring(override, context) || overrides.goesOn(override, part.place))
    }

    /** Whether the keys are the ones [override] is about. Under an audience one is a player inside, whom its lines call `protagonist`. */
    private fun isAbout(override: ResourceIdentity<*>): Boolean {
        val lines = linesOf(override)
        if (!overrides.isUnderAudience(override)) return lines.all { (key, at) -> isKey(key, at, null) }
        return players.values.distinct().any { player ->
            overrides.holds(override, player) && lines.all { (key, at) -> isKey(key, at, player) }
        }
    }

    private fun linesOf(override: ResourceIdentity<*>): List<Pair<VariableKey, ValueLocation>> = values.linesOf(override, declared)

    private fun isKey(
        key: VariableKey,
        at: ValueLocation,
        inside: Protagonist?,
    ): Boolean = formulas.key(key, at, inside) == part.place.keys[key.role]
}

/** Runs the formulas of overrides in [environment]. */
internal class OverrideFormulas(
    overrides: EngineOverrides,
    private val environment: SourceEvaluationEnvironment,
    private val values: ValueReads,
    private val reads: QueryReads<ValueSource>,
    private val time: (() -> Instant)?,
    private val run: FormulaRun?,
) {
    /** What every formula of an override reads as the server. */
    val engine = EngineSlot.Local.slot to environment.binding(EngineDefinition.id.use()).toValueAny(overrides.engine, environment)

    /** Who the line [at] a place says the [key] is, for the player [inside] an audience when it hangs under one. Null is nobody. */
    fun key(
        key: VariableKey,
        at: ValueLocation,
        inside: Protagonist?,
    ): KeyValue? {
        val asked =
            inside?.let {
                mapOf(
                    PROTAGONIST_SLOT to environment.binding(ProtagonistDefinition.id.use()).toValueAny(it, environment),
                )
            }
        return answer(at, asked.orEmpty() + engine)?.let { values.keyValue(key, it, environment) }
    }

    /** Whether the During of [override] holds for the keys in [context]. Without an answer it does not. */
    fun isDuring(
        override: ResourceIdentity<*>,
        context: Map<String, Any?>,
    ): Boolean = answer(VariableOverrideFields.during.path.of(override), context) == true

    /** What is at [at], or null when that has no answer. One that needs a time or a run makes the reader need it too. */
    fun answer(
        at: ValueLocation,
        given: Map<String, Any?>,
    ): Any? =
        when (val outcome = evaluated(at, given)) {
            is Evaluation.Value -> environment.resolve(outcome.value)
            is Evaluation.Failed if outcome.reason in ASKED_AGAIN -> throw FailedEvaluation(outcome.reason)
            else -> null
        }

    /**
     * The value at [at] given only what its formula reads of [given] and of the value [below] it, so readers for whom the
     * rest differs share one answer.
     */
    fun evaluated(
        at: ValueLocation,
        given: Map<String, Any?>,
        below: (() -> Any?)? = null,
    ): Evaluation<Any?> =
        with(reads) {
            val used =
                read(FormulasIn(at))
                    .firstOrNull { it.holder == at }
                    ?.let { read(CheckFormula(it.at)) }
                    ?.reads
                    ?.let { needed -> needed.context + needed.undeclaredSlots.map { it.name } }
                    .orEmpty()
            val kept = if (below != null && KEPT_VALUE in used) mapOf(KEPT_VALUE to below()) else emptyMap()
            val inputs = given.filterKeys { it in used } + kept
            asked(time, run) { now, rolled -> Evaluate(at, inputs, now = now, run = rolled) }
        }

    private companion object {
        val ASKED_AGAIN = setOf(FormulaFailure.NoTime, FormulaFailure.NoRun)
    }
}

private fun ValuePath.of(override: ResourceIdentity<*>) = ValueLocation(resource = override.resource.toSkir(), path = this)

/** The [declared] keys [override] has a line for, each with where that is. */
private fun ValueReads.linesOf(
    override: ResourceIdentity<*>,
    declared: List<VariableKey>,
): List<Pair<VariableKey, ValueLocation>> =
    overrideLines(override.resource.toSkir()).mapNotNull { line -> declared.firstOrNull { it.id == line.key }?.let { it to line.at } }

/**
 * The rows of [variable] its overrides on this engine can change now, given the [players] this engine has. A key an override
 * says nothing about can be any of those when it is a player. When it is anything else nobody can list who it can be, so
 * that override is left out.
 */
internal fun ValueReads.overriddenRows(
    variable: com.typewritermc.types.ResourceId,
    players: Collection<Protagonist>,
    overrides: EngineOverrides,
    formulas: OverrideFormulas,
): Set<Place> = overrides.on(variable.toSkir()).flatMapTo(linkedSetOf()) { rowsOf(it, variable, players, overrides, formulas) }

/** The rows of [variable] that [override] is about now, as [overriddenRows] tells. */
internal fun ValueReads.rowsOf(
    override: ResourceIdentity<*>,
    variable: com.typewritermc.types.ResourceId,
    players: Collection<Protagonist>,
    overrides: EngineOverrides,
    formulas: OverrideFormulas,
): List<Place> {
    val declared = variableKeys(variable)

    fun rows(inside: Protagonist?): List<Place> {
        val lines = linesOf(override, declared)
        // Left alone, the only player key is who is inside. Of several, a line says which one is.
        val open = if (inside != null && declared.count { it.isPlayer } == 1) listOf(inside) else players
        val choices =
            declared.map { key ->
                val line = lines.firstOrNull { it.first == key }
                when {
                    line != null -> key.role to listOfNotNull(formulas.key(key, line.second, inside))
                    key.isPlayer -> key.role to open.map { Owner.One(it) }
                    else -> return emptyList()
                }
            }
        return choices
            .fold(listOf(emptyMap<String, KeyValue>())) { made, (role, given) ->
                made.flatMap { keys ->
                    given.map { keys + (role to it) }
                }
            }.map { Place(variableRows(variable), it, ValuePath.root) }
    }
    return if (overrides.isUnderAudience(override)) {
        players.filter { overrides.holds(override, it) }.flatMap { rows(it) }
    } else {
        rows(null)
    }
}

internal val VariableKey.isPlayer: Boolean get() = type == ProtagonistDefinition.id.use()

/** One line of an override, which says who its [key] is with the formula or value [at] a place. The key goes by its id. */
data class OverrideLine(
    val key: String,
    val type: TypeUse,
    val at: ValueLocation,
)

/** The keys the override [resource] says something about. The others can be anyone. */
fun ValueReads.overrideLines(resource: ResourceId): List<OverrideLine> {
    val list = VariableOverrideFields.keys.path
    val stored = (value(ValueLocation(resource = resource, path = list)) as? Availability.Available)?.value ?: return emptyList()
    return stored.filled().map { filled ->
        val at = list.item(filled.item).field(InputValue<*>::value.name)
        OverrideLine(filled.input, filled.type, ValueLocation(resource = resource, path = at))
    }
}

/** The id of the one field the override [resource] changes, or empty when it changes the one value of its variable. */
fun ValueReads.overriddenField(resource: ResourceId): String {
    val at = ValueLocation(resource = resource, path = VariableOverrideFields.field.path)
    return ((value(at) as? Availability.Available)?.value as? DataValue.StringValueWrapper)?.value.orEmpty()
}

/** One value a variable keeps for its keys: its only one, or the field with this [id] and [name]. Unsaved it is what is at [default]. */
data class KeptPart(
    val id: String,
    val name: String,
    val type: TypeUse,
    val default: ValueLocation,
)

/** Everything the variable [resource] keeps apart, which an override can change by itself. */
context(reads: QueryReads<ValueSource>)
fun keptParts(resource: ResourceId): List<KeptPart> =
    when (val holds = reads.read(HoldsOf(resource))) {
        null -> emptyList()
        is VariableHolds.One -> listOf(KeptPart("", "", holds.type, holds.default))
        is VariableHolds.Things -> holds.fields.map { KeptPart(it.id, it.name, it.type, it.default) }
    }

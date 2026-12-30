package com.typewritermc.formula.execution

import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Thing
import com.typewritermc.live.ShownByKey
import com.typewritermc.stored.OverrideInForce
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.ToldValue
import com.typewritermc.stored.usePath
import com.typewritermc.types.toResourceId
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Instant

/**
 * The rows of [variable] that overrides here can change now, for the [players] this engine has. The realm can only be told
 * about those.
 */
context(reads: QueryReads<ValueSource>)
fun overriddenRows(
    variable: ResourceId,
    players: Collection<Protagonist>,
    time: () -> Instant,
): Set<Place> {
    val values = valuesOf(reads)
    val overrides = checkNotNull(values.overrides) { "Only an engine has overrides" }
    val environment = SourceEvaluationEnvironment(reads, time = time, run = FormulaRun.Once)
    val formulas = OverrideFormulas(overrides, environment, values, reads, time, FormulaRun.Once)
    return values.overriddenRows(variable.toResourceId(), players, overrides, formulas)
}

/** Whether the During of [override] holds now for each row of [variable] it is about, for the [players] this engine has. */
context(reads: QueryReads<ValueSource>)
fun duringOf(
    override: ResourceIdentity<*>,
    variable: ResourceId,
    players: Collection<Protagonist>,
    time: () -> Instant,
): Map<Place, Boolean> {
    val values = valuesOf(reads)
    val overrides = checkNotNull(values.overrides) { "Only an engine has overrides" }
    val environment = SourceEvaluationEnvironment(reads, time = time, run = FormulaRun.Once)
    val formulas = OverrideFormulas(overrides, environment, values, reads, time, FormulaRun.Once)
    val id = variable.toResourceId()
    return values.rowsOf(override, id, players, overrides, formulas).associateWith { place ->
        val row = place.thing()
        val keys = values.variableKeys(id).associate { it.name to values.keyOf(row, it, environment) }
        val use = environment.useOf(id, values.copyOf(id, place.usePath))
        formulas.isDuring(override, use + keys + formulas.engine)
    }
}

/** What the overrides here make of each value of the row [of] a variable that one changes now, by the id of its field. */
context(reads: QueryReads<ValueSource>)
fun toldValues(
    of: Identity,
    time: () -> Instant,
): Map<String, ToldValue> {
    val environment = SourceEvaluationEnvironment(reads, time = time, run = FormulaRun.Once)
    return environment.overriddenAt(valuesOf(reads).rowOf(of as Thing<*>)).mapValues { (_, made) ->
        val (part, overridden) = made
        val stored = environment.storedAs(part.type, overridden.value) ?: DataValue.NULL
        ToldValue(DataValue.serializer.toJsonCode(stored), overridden.by.map { OverrideInForce(it.resource, it.path) })
    }
}

/**
 * What the overrides here make of [value], something of the game, as Kotlin holds it: for [player], or for nobody when it
 * has no player among its keys. When there are several it is a [ShownByKey]. Null is that none is in force, or that the
 * value is not about such a [player].
 */
context(reads: QueryReads<ValueSource>)
fun shownTo(
    player: Protagonist?,
    value: ResourceId,
    time: () -> Instant,
): Any? {
    val values = valuesOf(reads)
    val environment = SourceEvaluationEnvironment(reads, time = time, run = FormulaRun.Once)
    val keys = values.variableKeys(value.toResourceId())
    val whose = keys.filter { it.isPlayer }.let { if (it.isEmpty()) null else it.single() }
    if ((whose == null) != (player == null)) return null
    val made =
        overriddenRows(value, setOfNotNull(player), time)
            .filter { whose == null || it.keys[whose.role] == player?.let(Owner::One) }
            .mapNotNull { row ->
                environment
                    .overriddenAt(row)
                    .values
                    .singleOrNull()
                    ?.let { row to it }
            }.associate { (row, one) -> row to environment.native(one.first.type, one.second.value) }
    val which = keys.singleOrNull { it != whose } ?: return made.values.singleOrNull()
    if (made.isEmpty()) return null
    return ShownByKey(
        made.entries.associate { (row, item) ->
            val key = checkNotNull(values.keyOf(row.thing(), which, environment)) { "A row has every key" }
            checkNotNull(environment.native(which.type, key)) to item
        },
    )
}

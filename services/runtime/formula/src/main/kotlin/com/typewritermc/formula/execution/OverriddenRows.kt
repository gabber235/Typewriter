package com.typewritermc.formula.execution

import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Thing
import com.typewritermc.stored.Place
import com.typewritermc.stored.ToldValue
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
        ToldValue(DataValue.serializer.toJsonCode(stored), overridden.by)
    }
}

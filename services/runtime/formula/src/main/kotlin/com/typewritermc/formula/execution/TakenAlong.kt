package com.typewritermc.formula.execution

import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.NamedResource
import com.typewritermc.formula.check.ReadAs
import com.typewritermc.formula.check.namedResources
import com.typewritermc.formula.eval.ChangeEnvironment
import com.typewritermc.formula.eval.evaluateLocals
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.stableId
import com.typewritermc.formula.stableRandom
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulasIn
import com.typewritermc.formula.values.NamedAs
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.Thing
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Place
import com.typewritermc.stored.Settable
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.ThingTransaction
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.typed_value.PortableValue
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.random.Random
import kotlin.time.Instant

/**
 * The variables the formula at [at] asks what they read as with their overrides, also in a Definition it uses. A name alone
 * does too, except where [savedAlone], as in changes.
 */
data class AskedOverrides(
    val at: ValueLocation,
    val savedAlone: Boolean,
) : Query<ValueSource, Set<ResourceId>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Set<ResourceId> =
        reads
            .read(CheckFormula(at))
            ?.tree
            ?.namedResources()
            .orEmpty()
            .flatMapTo(linkedSetOf()) { asked(it) }

    context(reads: QueryReads<ValueSource>)
    private fun asked(named: NamedResource): Set<ResourceId> {
        if (named.asked == ReadAs.SAVED) return emptySet()
        val values = valuesOf(reads)
        val resource = named.id.toSkir()
        if (values.hasRows(resource)) {
            val readsSaved = named.asked == null && savedAlone && !values.isGiven(resource)
            return if (readsSaved) emptySet() else setOf(resource)
        }
        val definition = values.export(resource) ?: return emptySet()
        return reads.read(FormulasIn(definition)).flatMapTo(linkedSetOf()) { reads.read(AskedOverrides(it.at, savedAlone)) }
    }

    override fun onCycle(members: Set<GraphKey<*>>): Set<ResourceId> = emptySet()
}

/**
 * What the overrides in force here make of each variable these changes ask that of, by [takenKey], which is no text where
 * none changes it. Only an engine knows, while the realm decides, so the answers go along with the changes. The changes are
 * tried on what this engine has to find which rows they ask about, rolling from the [seed] they are made with later, and
 * nothing of that is kept.
 */
context(reads: QueryReads<ValueSource>)
fun CheckedFormula.takenAlong(
    environment: SourceEvaluationEnvironment,
    locals: Map<String, Any?>,
    at: ValueLocation,
    seed: String,
): Map<String, String> {
    val published = valuesOf(reads)
    val tried = Tried(environment.now, Seeded(seed)) { published.stored(it, environment) }
    val values = TriedValues(published, tried, environment)
    val taken = linkedMapOf<String, String>()
    val trying =
        environment.trying(values, locals) { part, made ->
            val stored = made?.let { environment.storedAs(part.type, it.value) ?: DataValue.NULL }
            taken[values.takenKey(part)] = stored?.let(DataValue.serializer::toJsonCode).orEmpty()
        }
    val rows = StoredVariableRows(values, tried, reads, environment, locals, trying)
    // Whatever goes wrong here goes wrong for the realm as well, which then says so.
    with(ChangeEnvironment(tried, rows, { trying }, {})) { tree.evaluateLocals(locals, at) }
    return taken
}

/** What changes that were made elsewhere call [part] in what they took along. */
internal fun ValueReads.takenKey(part: VariablePart): String =
    StoredPlace.serializer.toJsonCode(StoredCodec(catalog, bindings).wire(part.place)) + "#" + part.field

/** What is stored at [place] as a transaction gives it: the value as Kotlin holds it, or the fields that were written. */
context(reads: QueryReads<ValueSource>)
private fun ValueReads.stored(
    place: Place,
    environment: SourceEvaluationEnvironment,
): Any? {
    val variable = (place.declaration as Declaration.Content).resource.toSkir()
    return when (val holds = reads.read(HoldsOf(variable))) {
        is VariableHolds.One -> storedValue(place, checkNotNull(export(variable)), reads)?.let { environment.native(holds.type, it) }
        else -> storedFields(place)
    }
}

/** [values] with what [tried] wrote over what is stored. */
private class TriedValues(
    private val values: ValueReads,
    private val tried: Tried,
    private val environment: SourceEvaluationEnvironment,
) : ValueReads by values {
    @Suppress("UNCHECKED_CAST")
    override fun storedValue(
        place: Place,
        at: ValueLocation,
        reads: QueryReads<ValueSource>,
    ): Any? {
        if (place !in tried.written) return values.storedValue(place, at, reads)
        val binding = environment.binding(checkNotNull(reads.read(NamedAs(at.resource)))) as NativeBinding<Any>
        return tried.written[place]?.let { binding.toValueAny(it, environment) }
    }

    override fun storedFields(place: Place): StoredFields? =
        if (place in tried.written) tried.written[place] as StoredFields? else values.storedFields(place)
}

/** What changes roll and how they call new things, the same wherever they run with this [seed]. */
private class Seeded(
    private val seed: String,
) {
    private val made = mutableMapOf<String, Int>()
    val random: Random by lazy { stableRandom(seed) }

    fun nextId(origin: String): String = stableId(seed, origin, made.merge(origin, 1, Int::plus).toString())
}

/** This write, which rolls and names new things as [seed] says. */
internal fun ThingTransaction.seededWith(seed: String): ThingTransaction {
    val seeded = Seeded(seed)
    return object : ThingTransaction by this {
        override val random: Random get() = seeded.random

        override fun nextId(origin: String): String = seeded.nextId(origin)
    }
}

/** Changes that are never made. What they did not write yet is as [stored] gives it. */
private class Tried(
    override val now: Instant,
    private val seeded: Seeded,
    private val stored: (Place) -> Any?,
) : ThingTransaction {
    /** What was written in each row, or null in one that was cleared. */
    val written = mutableMapOf<Place, Any?>()
    override val random: Random get() = seeded.random

    @Suppress("UNCHECKED_CAST")
    override fun <T : Any> read(place: Settable<T>): T? = (if (place.place in written) written[place.place] else stored(place.place)) as T?

    override fun <T : Any> set(
        place: Settable<T>,
        value: T,
    ) {
        written[place.place] = value
    }

    override fun clear(place: Settable<*>) {
        written[place.place] = null
    }

    override fun require(
        condition: Boolean,
        message: String?,
    ) = Unit

    override fun rows(
        within: Place,
        holding: DataValue?,
    ): Map<Place, Any> = emptyMap()

    override fun nextId(origin: String): String = seeded.nextId(origin)

    override fun end(
        thing: Thing<*>,
        row: Place,
    ) {
        written[row] = null
    }

    override fun keep(
        name: String,
        value: PortableValue,
    ) = Unit
}

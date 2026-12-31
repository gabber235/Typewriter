package com.typewritermc.formula.values

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.descendants
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.discovery.ReportedAnswer
import com.typewritermc.discovery.ReportedKey
import com.typewritermc.events.KEPT_VALUE
import com.typewritermc.formula.Deferred
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.books.bookUsedBy
import com.typewritermc.formula.books.usedBookType
import com.typewritermc.formula.check.ReadAs
import com.typewritermc.formula.check.readType
import com.typewritermc.formula.eval.CatalogEvaluationEnvironment
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.eval.evaluate
import com.typewritermc.formula.eval.refTo
import com.typewritermc.formula.execution.HoldsOf
import com.typewritermc.formula.execution.Overridden
import com.typewritermc.formula.execution.OverrideFormulas
import com.typewritermc.formula.execution.OverrideReader
import com.typewritermc.formula.execution.ThingField
import com.typewritermc.formula.execution.VariableHolds
import com.typewritermc.formula.execution.VariableKey
import com.typewritermc.formula.execution.VariablePart
import com.typewritermc.formula.execution.copyOf
import com.typewritermc.formula.execution.fieldsType
import com.typewritermc.formula.execution.keyOf
import com.typewritermc.formula.execution.madeBy
import com.typewritermc.formula.execution.namesItself
import com.typewritermc.formula.execution.rolesOf
import com.typewritermc.formula.execution.rowOf
import com.typewritermc.formula.execution.rowType
import com.typewritermc.formula.execution.takenKey
import com.typewritermc.formula.execution.thing
import com.typewritermc.formula.execution.thingType
import com.typewritermc.formula.execution.useKeyOf
import com.typewritermc.formula.execution.usePath
import com.typewritermc.formula.execution.variableKeys
import com.typewritermc.formula.execution.variablePlace
import com.typewritermc.formula.execution.variableRows
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.stableRandom
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.Thing
import com.typewritermc.identity.restsOn
import com.typewritermc.library.UsedBook
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.isThing
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.ResourceId
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.named
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import kotlin.random.Random
import kotlin.time.Instant
import skirout.kernel.v1.resource_id.ResourceId as SkirResourceId

/**
 * What evaluation asks a source, built per query run, so every read lands on the running query: a field through its
 * stored value, a name through its export's evaluation, and a deferred value through Evaluate at its location, keyed by
 * the [context] values the formula there declares. [time] gives the one time everything here is evaluated at, and is
 * called only when something reads the clock; without it, what reads the clock has no answer. The place is where the formula
 * running here stands and [run] what runs it, which decide what it rolls; without a run, what rolls has no answer. It runs
 * in the copies of [path], so a name means what is in the same copy.
 */
class SourceEvaluationEnvironment private constructor(
    private val reads: QueryReads<ValueSource>,
    private val values: ValueReads,
    private val running: Running,
    private val naming: Boolean = false,
    /** Told what overrides make of each variable a formula asks that of, while changes are only tried here. */
    private val trying: ((VariablePart, Overridden?) -> Unit)? = null,
) : CatalogEvaluationEnvironment(values.catalog, values.bindings) {
    constructor(
        reads: QueryReads<ValueSource>,
        context: Map<String, Any?> = emptyMap(),
        time: (() -> Instant)? = null,
        place: ValueLocation? = null,
        run: FormulaRun? = null,
        path: InstancePath = InstancePath(),
    ) : this(reads, valuesOf(reads), Running(context, time, place, run, path))

    /** With what, when, where, for what and in which copies a formula runs here. */
    private data class Running(
        val context: Map<String, Any?>,
        val time: (() -> Instant)?,
        val place: ValueLocation?,
        val run: FormulaRun?,
        val path: InstancePath,
    )

    private val context = running.context
    private val time = running.time
    private val run = running.run

    override val path: InstancePath get() = running.path

    override fun resolve(value: Any?): Any? =
        if (value is DeferredQuery) {
            when (val outcome = with(reads) { asked(time, run) { now, rolled -> value.query.copy(now = now, run = rolled) } }) {
                is Evaluation.Failed -> throw FailedEvaluation(outcome.reason, origin = outcome)
                else -> outcome.orThrowDependency(value.at)
            }
        } else {
            super.resolve(value)
        }

    override fun evaluateDeferred(value: Deferred): Any? {
        if (!naming) return with(reads) { value.value(context, time, run, path) }
        val failed =
            when (val outcome = with(reads) { evaluated(value.at, context, time, run, value.defaultsOf, path) }) {
                is Evaluation.Value -> return outcome.value
                is Evaluation.Failed -> outcome
                Evaluation.NotEvaluated -> Evaluation.Failed(value.at, FormulaFailure.Dependency(value.at.resource))
            }
        throw FailedEvaluation(failed.reason, origin = failed)
    }

    /**
     * [value], which was read at [at], with every part of it evaluated in this one context. A part that fails fails the
     * whole, and the answer names where that part sits, unlike a formula that reads it, which only depends on it.
     */
    fun complete(
        value: Any?,
        at: ValueLocation,
    ): Evaluation<Any?> = answered(at) { naming().force(value) }

    /**
     * What lies at [path] inside [value], a value of [type] a formula at [at] gave, completed as [complete] does. What it
     * passes on the way is evaluated one level only. Null when that value has no such part, as a stored one that lacks
     * it: a list a formula gives has no item ids, so no path leads into one.
     */
    fun part(
        type: TypeUse,
        value: Any?,
        path: List<PathSegment>,
        at: ValueLocation,
    ): Evaluation<GivenPart?> =
        answered(at) {
            val parts = naming()
            var part = GivenPart(type, value)
            for (segment in path) {
                val name = (segment as? PathSegment.FieldWrapper)?.value?.name ?: return@answered null
                val record = parts.resolve(part.value) as? RecordValue ?: return@answered null
                val field = checked(record.type).schema.fields.firstOrNull { it.key == name } ?: return@answered null
                if (name !in record.fields) return@answered null
                part = GivenPart(readType(field.type), record.fields[name])
            }
            GivenPart(part.type, parts.force(part.value))
        }

    /** This environment, whose failures name the part of a value that failed. */
    internal fun naming(): SourceEvaluationEnvironment = SourceEvaluationEnvironment(reads, values, running, naming = true)

    private inline fun <T> answered(
        at: ValueLocation,
        read: () -> T,
    ): Evaluation<T> =
        try {
            Evaluation.Value(read())
        } catch (failed: FailedEvaluation) {
            failed.origin ?: Evaluation.Failed((failed.reason as? FormulaFailure.Duplicate)?.at ?: at, failed.reason)
        }

    override val now: Instant get() = time?.invoke() ?: throw FailedEvaluation(FormulaFailure.NoTime)

    override val random: Random by lazy {
        val place = ValueLocation.serializer.toJsonCode(checkNotNull(running.place) { "Only a formula at a place can roll" })
        // Each copy of a formula rolls for itself.
        val from = (listOf(place) + path.segments).joinToString("|")
        when (run) {
            null -> throw FailedEvaluation(FormulaFailure.NoRun)
            FormulaRun.Once -> stableRandom(from)
            is FormulaRun.Of -> stableRandom(run.id, from)
        }
    }

    override fun at(path: InstancePath) = SourceEvaluationEnvironment(reads, values, running.copy(path = path), naming, trying)

    override fun everyUse(
        book: ResourceId,
        from: ResourceId,
    ): List<Any?> =
        values.copies
            ?.usesNamedFrom(from.toSkir(), book.toSkir())
            .orEmpty()
            .map { used(it, book.toSkir()) }

    /** The [use] of [book] in the copy that is meant where this runs. */
    private fun used(
        use: SkirResourceId,
        book: SkirResourceId,
    ): Any? {
        val around = values.copies?.pathOf(use, path.segments).orEmpty()
        return useAt(InstancePath(around + use.value), usedBookType(book))
    }

    private fun useAt(
        path: InstancePath,
        type: TypeUse,
    ): Any? = kotlinBinding(type).toValueAny(UsedBook<Any?>(path), this)

    /** Which use the [copy] of [variable] is of, by the name that has outside its book. Nothing for one in no reusable book. */
    internal fun useOf(
        variable: ResourceId,
        copy: InstancePath,
    ): Map<String, Any?> = values.useKeyOf(variable)?.let { mapOf(it.name to useAt(copy, it.type)) }.orEmpty()

    /** The stored value of [field] on [resource] as the walk builds it: a Var or function typed field stays deferred. */
    override fun fieldOf(
        resource: ResourceId,
        field: String,
    ): Any? {
        val at = ValueLocation.of(resource.toSkir()).field(field)
        val type = values.resourceType(resource.toSkir()) ?: throw dependency(at)
        val declared =
            type.schema.fields
                .singleOrNull { it.key == field }
                ?.type ?: throw dependency(at)
        val value =
            when (val stored = values.value(at)) {
                is Availability.Available -> stored.value
                is Availability.Unavailable -> throw FailedEvaluation(FormulaFailure.Unfilled(at))
                is Availability.Failed -> throw dependency(at)
            }
        return value.toFormulaValue(declared, at, catalog)
    }

    override fun exported(
        resource: ResourceId,
        keys: Map<String, Any?>,
        asked: ReadAs?,
    ): Any? {
        values.bookUsedBy(resource.toSkir())?.let { return used(resource.toSkir(), it) }
        val at = values.export(resource.toSkir()) ?: return refTo(resource)
        val context = if (keys.isEmpty()) context else context + keys
        if (values.hasRows(at.resource)) {
            val place = values.variablePlace(resource, context, this)
            if (reads.read(HoldsOf(at.resource)) is VariableHolds.Things) return thingValue(place)
            val holds = reads.read(HoldsOf(at.resource)) as VariableHolds.One
            return readAs(asked, VariablePart(resource, place, holds.type, holds.default)) {
                keptAt(place, at) ?: default(at, context)
            }
        }
        return default(at, context)
    }

    /** What is stored at [place], or null when nothing is, as for whatever the game gives. */
    private fun keptAt(
        place: Place,
        at: ValueLocation,
    ): Any? = if (values.isGiven(at.resource)) null else values.storedValue(place, at, reads)

    /** Whether a name alone reads what is saved here. */
    private val savedByDefault: Boolean get() = trying != null || values.readsSaved

    /** The value of [part] that is [asked] for: [saved], or what the overrides in force make of that. */
    private fun readAs(
        asked: ReadAs?,
        part: VariablePart,
        saved: () -> Any?,
    ): Any? {
        // The realm cannot ask the game, so a change is given what a name alone reads where its entry runs.
        val given = values.isGiven(part.variable.toSkir())
        if (asked == ReadAs.SAVED || (asked == null && !given && savedByDefault)) return saved()
        val taken = values.taken
        val changed = if (taken == null) overridden(part, saved) else takenAlong(part, taken)
        if (taken == null) trying?.invoke(part, changed ?: if (given && asked != ReadAs.OVERRIDDEN) Overridden(saved()) else null)
        return if (changed == null && asked != ReadAs.OVERRIDDEN) saved() else changed?.value
    }

    /**
     * What the entry took along of [part], which decides, also when nothing changed it there. Reading what is saved instead
     * of something that did not come along would store a wrong value without a word.
     */
    private fun takenAlong(
        part: VariablePart,
        taken: Map<String, DataValue?>,
    ): Overridden? {
        val key = values.takenKey(part)
        if (key !in taken) throw FailedEvaluation(FormulaFailure.NotTakenAlong(resourceName(part.variable)))
        return taken[key]?.let { Overridden(it.toFormulaValue(part.type, part.default, catalog)) }
    }

    /**
     * This one while changes are only tried, given [context] and with what is stored in [values]: a name alone reads what is
     * saved, also in a Definition.
     */
    internal fun trying(
        values: ValueReads,
        context: Map<String, Any?>,
        told: (VariablePart, Overridden?) -> Unit,
    ) = SourceEvaluationEnvironment(reads, values, running.copy(context = context), trying = told)

    /** What the overrides in force make of [part], which is [saved], or null when none is. */
    private fun overridden(
        part: VariablePart,
        saved: () -> Any?,
    ): Overridden? {
        val here = values.overrides ?: return values.told(part)
        return OverrideReader(here, part, this, values, OverrideFormulas(here, this, values, reads, time, run)).read(saved)
    }

    /** Each value of the row at [place] that overrides in force change, by the id of its field, with what they make of it. */
    internal fun overriddenAt(place: Place): Map<String, Pair<VariablePart, Overridden>> {
        val thing = place.thing()
        val variable = thing.variable
        val parts: List<Pair<VariablePart, () -> Any?>> =
            when (val holds = reads.read(HoldsOf(variable.toSkir()))) {
                null -> {
                    emptyList()
                }

                is VariableHolds.One -> {
                    val at = checkNotNull(values.export(variable.toSkir()))
                    val keys by lazy { values.variableKeys(variable).associate { it.name to values.keyOf(thing, it, this) } }
                    val saved = { keptAt(place, at) ?: default(at, context + keys, values.copyOf(variable, thing.usePath)) }
                    listOf(VariablePart(variable, place, holds.type, holds.default) to saved)
                }

                is VariableHolds.Things -> {
                    val row = values.storedFields(place)
                    // One that was never made, or that ended, is no thing to change.
                    if (row == null && values.madeBy(variable) != null) return emptyMap()
                    holds.fields.map { field ->
                        val saved = {
                            row?.values?.get(field.id)?.toFormulaValue(field.type, field.default, catalog) ?: default(field, thing)
                        }
                        VariablePart(variable, place, field.type, field.default, field.id) to saved
                    }
                }
            }
        return parts.mapNotNull { (part, saved) -> overridden(part, saved)?.let { part.field to (part to it) } }.toMap()
    }

    private fun default(
        at: ValueLocation,
        context: Map<String, Any?>,
        path: InstancePath = this.path,
    ): Any? {
        val site = if (trying == null) null else reads.read(FormulasIn(at)).firstOrNull { it.holder == at }
        // What is remembered of a Definition was worked out with every name alone read as it is now.
        val tree = site?.let { reads.read(CheckFormula(it.at)) }?.takeIf { it.problems.isEmpty() }?.tree
        val given =
            if (tree == null) {
                with(reads) { evaluated(at, context, time, run, path = path) }
            } else {
                with(if (path == this.path) this else at(path)) { tree.evaluate(context, site.at) }
            }
        return given.orThrowDependency(at)
    }

    /** The thing whose fields the row at [place] keeps, whether or not one was written yet. */
    internal fun thingValue(place: Place): Any? {
        val thing = place.thing()
        return binding(thingType(thing.variable.toSkir())).toValueAny(thing, this)
    }

    /**
     * What During and Value of an override read by the name of each key of the row at [place]. The key Typewriter fills in
     * says nothing on its own, so its name is the thing itself, as [FormulasOf] types it.
     */
    internal fun keysInOverride(place: Place): Map<String, Any?> {
        val thing = place.thing()
        val itself = values.namesItself(thing.variable.toSkir(), reads.read(HoldsOf(thing.variable.toSkir())))
        return values
            .variableKeys(thing.variable)
            .associate { it.name to if (it == itself) thingValue(place) else values.keyOf(thing, it, this) }
    }

    /** [value], a thing of [variable], as Kotlin holds it. */
    internal fun thing(
        variable: ResourceId,
        value: Any,
    ): Thing<*> = binding(thingType(variable.toSkir())).fromValueAny(value, this) as Thing<*>

    override fun partOf(
        variable: ResourceId,
        thing: Any,
        name: String,
        asked: ReadAs?,
    ): Any? {
        // Nothing is stored of a thing while its rules are tried on what it starts with, which is a record of that.
        (thing as? RecordValue)?.takeIf { it.type == fieldsType(variable.toSkir()) }?.let { return it.fields[name] }
        val held = thing(variable, thing)
        values.variableKeys(variable).firstOrNull { it.name == name }?.let { return values.keyOf(held, it, this) }
        val field = checkNotNull(field(variable, name)) { "The checker found $name in what ${resourceName(variable)} holds." }
        val place = values.rowOf(held)
        val row = values.storedFields(place)
        if (row == null && values.madeBy(variable) != null) dropped(variable)
        return readAs(asked, VariablePart(variable, place, field.type, field.default, field.id)) {
            row?.values?.get(field.id)?.toFormulaValue(field.type, field.default, catalog) ?: default(field, held)
        }
    }

    override fun everyRow(
        variable: ResourceId,
        keys: Map<String, Any?>,
        value: Any?,
    ): List<Any?> {
        val within = values.variableRows(variable, keys, this)
        within.keys.values
            .filterIsInstance<Owner.One>()
            .forEach { requireThere(it.identity) }
        val codec = StoredCodec(catalog, values.bindings)
        val holds = checkNotNull(reads.read(HoldsOf(variable.toSkir()))) { "${resourceName(variable)} holds nothing" }
        val holding = value?.let { storedAs((holds as VariableHolds.One).type, it) }
        val declared = values.variableKeys(variable)
        // A row from before the variable had these keys is nobody's any more.
        val roles = values.rolesOf(variable, path)
        return values
            .storedRows(within, holding)
            .filterKeys { it.keys.keys == roles }
            .entries
            .sortedBy { (at, _) -> StoredPlace.serializer.toJsonCode(codec.wire(at)) }
            .map { (at, row) -> rowValue(at, row, holds, declared) }
    }

    private fun rowValue(
        at: Place,
        row: DataValue,
        holds: VariableHolds,
        keys: List<VariableKey>,
    ): Any? {
        if (holds !is VariableHolds.One) return thingValue(at)
        val thing = at.thing()
        val held = row.toFormulaValue(holds.type, holds.default, catalog)
        return RecordValue(
            rowType(thing.variable.toSkir()),
            keys.associate { it.name to values.keyOf(thing, it, this) } + (KEPT_VALUE to held),
        )
    }

    @Suppress("UNCHECKED_CAST")
    private fun kotlinBinding(type: TypeUse) = binding(type) as NativeBinding<Any>

    /** [value] as a [type] is stored, once everything it points to is known to be there. */
    internal fun storedAs(
        type: TypeUse,
        value: Any?,
    ): DataValue? = native(type, value)?.let(kotlinBinding(type)::encode)

    /** [value] as Kotlin holds a [type], once everything it points to is known to be there. */
    internal fun native(
        type: TypeUse,
        value: Any?,
    ): Any? {
        val binding = kotlinBinding(type)
        val given = binding.fromValueAny(force(value), this) ?: return null
        if (type is TypeUse.ScalarWrapper) return given
        val codec = StoredCodec(catalog, values.bindings)
        for (part in binding.encode(given).descendants()) if (part.value.isThing) requireThere(codec.identity(part.value))
        return given
    }

    /** Fails when [identity], or something it rests on, was made once and is dropped by now. */
    internal fun requireThere(identity: Identity) {
        goneOf(identity)?.let { dropped(it) }
    }

    /** The variable of what was dropped of [identity] and all it rests on, or null when all of that is there. */
    fun goneOf(identity: Identity): ResourceId? =
        (identity.restsOn + identity)
            .filterIsInstance<Thing<*>>()
            .firstOrNull { values.madeBy(it.variable) != null && values.storedFields(values.rowOf(it)) == null }
            ?.variable

    /** Fails because a thing of [variable] is not there any more. */
    internal fun dropped(variable: ResourceId): Nothing = throw FailedEvaluation(FormulaFailure.Dropped(resourceName(variable)))

    internal fun field(
        variable: ResourceId,
        name: String,
    ): ThingField? = (reads.read(HoldsOf(variable.toSkir())) as? VariableHolds.Things)?.fields?.firstOrNull { it.name == name }

    /** What [field] of [thing] reads while nothing is stored in it. */
    internal fun default(
        field: ThingField,
        thing: Thing<*>,
    ): Any? = default(field.default, emptyMap(), values.copyOf(thing.variable, thing.usePath))

    override fun typeName(id: TypeDefinitionId): String? =
        values.typeNames.entries
            .firstOrNull { (_, types) -> types.any { it.type.named?.definition == id } }
            ?.key

    /** The name a creator gave [id], or its id when it has none. */
    override fun resourceName(id: ResourceId): String {
        val at = ValueLocation.of(id.toSkir()).field("name")
        val stored = (values.value(at) as? Availability.Available)?.value
        return (stored as? DataValue.StringValueWrapper)?.value ?: id.value
    }

    override fun pathOf(resource: ResourceId): InstancePath =
        InstancePath(values.copies?.pathOf(resource.toSkir(), path.segments).orEmpty())

    override fun <T : Live> live(key: LiveKey<T>): LiveAnswer<T> = values.live(key)

    override fun <T : Live> liveAll(declaration: String): List<T> = values.liveAll(declaration)

    override fun fact(
        about: ReportedKey,
        value: Any,
        engine: Engine,
    ): ReportedAnswer? = values.facts(about, engine, reads)?.let { ReportedAnswer(it[value]) }

    override fun ensureCurrent() = reads.ensureCurrent()

    private fun dependency(at: ValueLocation) = FailedEvaluation(FormulaFailure.Dependency(at.resource))
}

/** One part of a value a formula gave, with the type its record says it reads as there. */
class GivenPart(
    val type: TypeUse,
    val value: Any?,
)

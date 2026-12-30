package com.typewritermc.formula.execution

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.CompleteValue
import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.item
import com.typewritermc.authoring.root
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.discovery.LiteralNames
import com.typewritermc.discovery.ReportedKey
import com.typewritermc.events.CalendarSubscriberDefinition
import com.typewritermc.events.CalendarSubscriberFields
import com.typewritermc.events.DeadlineSubscriberDefinition
import com.typewritermc.events.DeadlineSubscriberFields
import com.typewritermc.events.KEPT_VALUE
import com.typewritermc.events.PREVIOUS_VALUE
import com.typewritermc.events.RunsWhen
import com.typewritermc.events.VariableOverrideDefinition
import com.typewritermc.events.VariableOverrideFields
import com.typewritermc.events.VariableSubscriberDefinition
import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.books.BookCopies
import com.typewritermc.formula.books.useOf
import com.typewritermc.formula.chain.FormulaPlace
import com.typewritermc.formula.chain.PublishedOutputs
import com.typewritermc.formula.chain.chained
import com.typewritermc.formula.chain.parameters
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.CheckedChanges
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.check.PROTAGONIST_SLOT
import com.typewritermc.formula.check.isDeclared
import com.typewritermc.formula.check.kept
import com.typewritermc.formula.check.mayBeAbsent
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.applyChanges
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulaAbove
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasIn
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.KeptTypes
import com.typewritermc.formula.values.NamedAs
import com.typewritermc.formula.values.PriorityOf
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.evaluated
import com.typewritermc.formula.values.isVar
import com.typewritermc.formula.values.orThrowDependency
import com.typewritermc.formula.values.readable
import com.typewritermc.formula.values.slots
import com.typewritermc.formula.values.storedAt
import com.typewritermc.formula.values.toFormulaValue
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.UsedBook
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.KeyValue
import com.typewritermc.stored.OF_USE
import com.typewritermc.stored.ONLY_KEY
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Settable
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredInputs
import com.typewritermc.stored.StoredWrite
import com.typewritermc.stored.ThingTransaction
import com.typewritermc.stored.ToldOverrides
import com.typewritermc.stored.ToldValue
import com.typewritermc.stored.keysOfUse
import com.typewritermc.stored.serverOn
import com.typewritermc.stored.toldOverrides
import com.typewritermc.stored.usePath
import com.typewritermc.time.Recurrence
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.record
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import com.typewritermc.types.use
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.editor.v1.typed_value.PortableValue
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.ConcurrentHashMap
import kotlin.time.Instant

/** An immutable publication. Only checked expressions and published defaults are cached across submissions. */
@Suppress("LongParameterList")
class ExecutionValues(
    override val records: Map<ResourceId, AuthoringRecord>,
    val exports: Map<ResourceId, CompiledExport>,
    catalog: CheckedCatalog,
    override val bindings: NativeBindingRegistry,
    override val functions: Map<String, List<FormulaFunction>>,
    override val typeNames: Map<String, List<CatalogType>>,
    override val typeExtensions: Set<ExtensionName>,
    private val stored: RowReader? = null,
    private val transaction: ThingTransaction? = null,
    private val owners: Map<ResourceId, ResourceId> = emptyMap(),
    /** When this run evaluates; without it, a formula that reads the clock has no answer. */
    val now: Instant? = null,
    /** What the fields read here roll from. */
    private val rolls: FormulaRun = FormulaRun.Once,
    /** What chains carry through this publication; without it, no formula reads the output of an entry. */
    val outputs: PublishedOutputs? = null,
    override val literals: LiteralNames = LiteralNames.NONE,
    override val copies: BookCopies? = null,
    override val taken: Map<String, DataValue?>? = null,
    /** What was told of a row at the moment this run is about, which it reads instead of what is told by now. */
    private val toldThen: Map<Place, ToldOverrides?> = emptyMap(),
    /** The publication this is one run of, which keeps what it worked out for every run. */
    private val publication: ExecutionValues? = null,
) : ValueSource,
    ValueReads {
    override val catalog: CheckedCatalog = PublishedCatalog(catalog)

    @OptIn(GeneratedSdkApi::class)
    override fun storedValue(
        place: Place,
        at: ValueLocation,
        reads: QueryReads<ValueSource>,
    ): Any? {
        val tx = transaction ?: return super.storedValue(place, at, reads)
        val native = tx.read(Settable<Any>(place) { place.keys }) ?: return null
        val type = checkNotNull(reads.read(NamedAs(at.resource)))
        return binding(type).toValueAny(native, environment(reads))
    }

    @OptIn(GeneratedSdkApi::class)
    override fun storedFields(place: Place): StoredFields? {
        val tx = transaction ?: return super.storedFields(place)
        return tx.read(Settable<Any>(place) { place.keys }) as StoredFields?
    }

    override fun storedRows(
        within: Place,
        holding: DataValue?,
    ): Map<Place, DataValue> {
        val tx = transaction ?: return super.storedRows(within, holding)
        val variable = within.declaration as Declaration.Content
        return tx.rows(within, holding).mapValues { (_, row) -> encode(variable, row) }
    }

    /** A transaction reads the report as it stands for this attempt, so what it decided on is checked with the rest. */
    @OptIn(GeneratedSdkApi::class)
    override fun facts(
        about: ReportedKey,
        engine: Engine,
        reads: QueryReads<ValueSource>,
    ): Map<Any, Any>? {
        val tx = transaction ?: return super.facts(about, engine, reads)
        val place = about.place(engine)
        return tx.read(Settable<ServerReport>(place) { place.keys })?.let(about::facts)
    }

    override val readsSaved: Boolean get() = transaction != null

    override fun told(part: VariablePart): Overridden? {
        val told = toldAt(part.place)?.values?.get(part.field) ?: return null
        return Overridden(told.read().toFormulaValue(part.type, part.default, catalog))
    }

    /** What servers that are on told of the row of a variable at [place], or null when none of their overrides changes it. */
    fun toldAt(place: Place): ToldOverrides? {
        if (place in toldThen) return toldThen[place]
        if (!hasStoredValues || place.variable() !in overriding) return null
        val told = toldOf(place)?.let { kept(toldOverrides(it)) } ?: return null
        return told.takeIf { it.by.any { server -> kept(serverOn(server.engine))?.run == server.run } }
    }

    /** What is stored at [place], a row that Kotlin declares. */
    @Suppress("UNCHECKED_CAST")
    private fun <T : Stored> kept(place: Settable<T>): T? {
        transaction?.let { return it.read(place) }
        val codec = StoredCodec(catalog, bindings)
        return storedRow(codec.wire(place.place))?.let { codec.record(it) as T }
    }

    private fun ToldValue.read(): DataValue = DataValue.serializer.fromJsonCode(value)

    private val graph = TrackedGraph<ValueSource>(this)

    override fun values(reads: QueryReads<ValueSource>) = this

    override val hasStoredValues: Boolean get() = stored != null || transaction != null

    override fun storedRow(query: StoredPlace): DataValue? = view.row(query)

    override fun storedRows(query: StoredPlace): Map<StoredPlace, DataValue> = view.rows(query)

    private val view: RowReader get() = checkNotNull(stored) { "Stored values require a runtime view" }

    override fun owner(resource: ResourceId) = owners[resource]

    override fun record(resource: ResourceId) = records[resource]

    override fun resourceType(resource: ResourceId) = record(resource)?.let { catalog.completeTypeOf(resource, it.configuration) }

    override fun names(
        at: ValueLocation,
        name: String,
    ) = emptyList<ResourceId>()

    override fun outputs(
        entry: ResourceId,
        place: FormulaPlace,
    ) = outputs?.readable(entry, place).orEmpty()

    override fun outputNames(entry: ResourceId) = outputs?.names(entry).orEmpty()

    override fun exportOf(resource: ResourceId) = exports[resource]

    override fun value(at: ValueLocation): Availability<DataValue> =
        record(at.resource)?.storedAt(at.resource, at.path, catalog)?.second?.let { Availability.Available(it) }
            ?: Availability.Unavailable(listOf(at))

    private fun <T> read(block: (QueryReads<ValueSource>) -> T): T = GraphWork.counted(record = {}) { block(graph.pin(it)) }

    @Suppress("UNCHECKED_CAST")
    private fun binding(type: TypeUse) = bindings.bind((catalog.resolve(type) as Resolution.Ready).value) as NativeBinding<Any>

    private fun environment(
        reads: QueryReads<ValueSource>,
        context: Map<String, Any?> = emptyMap(),
        path: InstancePath = InstancePath(),
    ) = SourceEvaluationEnvironment(reads, context, time, run = rolls, path = path)

    /** The entries that run for each change of a variable, by that variable. */
    val subscribers: Map<ResourceId, List<ResourceId>> by lazy {
        publication?.subscribers ?: byVariable(VariableSubscriberDefinition.id, VariableSubscriberFields.variable.path)
    }

    /** The entries that wait for a moment a variable says, by that variable. */
    val waiting: Map<ResourceId, List<ResourceId>> by lazy {
        publication?.waiting ?: byVariable(DeadlineSubscriberDefinition.id, DeadlineSubscriberFields.variable.path)
    }

    /** The overrides of each variable that has one. */
    val overriding: Map<ResourceId, List<ResourceId>> by lazy {
        publication?.overriding ?: byVariable(VariableOverrideDefinition.id, VariableOverrideFields.variable.path)
    }

    /** What starts the entry [entry], which follows a variable. */
    fun runsWhen(entry: ResourceId): RunsWhen =
        read(ValueLocation(resource = entry, path = VariableSubscriberFields.runsWhen.path)) as? RunsWhen ?: RunsWhen.ReadsDifferently

    /** The schedule of each entry that has one. One that cannot be read fails only for whoever asks for it. */
    val calendars: Map<ResourceIdentity<*>, Lazy<PublishedSchedule>> by lazy {
        entriesOf(CalendarSubscriberDefinition.id).flatMap(::copiesOf).associateWith { entry -> lazy { schedule(entry) } }
    }

    private fun schedule(entry: ResourceIdentity<*>): PublishedSchedule {
        val at = ValueLocation(resource = entry.resource.toSkir(), path = CalendarSubscriberFields.schedule.path)
        val recurrence = checkNotNull(read(at, path = entry.path) as? Recurrence) { "${nameOf(at.resource)} has no schedule" }
        return PublishedSchedule(recurrence, DataValue.serializer.toJsonCode((value(at) as Availability.Available).value))
    }

    private fun entriesOf(type: TypeDefinitionId): List<ResourceId> =
        records.filterValues { catalog.isNominalSubtype(it.configuration.definition, type) }.keys.sortedBy { it.value }

    /** The path of the copy of its variable that the row at [place] is of, which is empty for one in no reusable book. */
    fun copyOf(place: Place): InstancePath {
        val variable = (place.declaration as? Declaration.Content)?.resource ?: return place.usePath
        return copyOf(variable, place.usePath)
    }

    /** Where what [place] says of the copy it is of is saved. The use that took the place of a selection has no part in that. */
    internal fun savedAt(place: Place): Place {
        val path = place.usePath.segments
        val saved = copies?.savedPath(path) ?: path
        return if (saved == path) place else place.copy(keys = place.keys - OF_USE + keysOfUse(InstancePath(saved)))
    }

    /** Every copy of [resource] that runs, which is itself for one in no reusable book. */
    fun copiesOf(resource: ResourceId): List<ResourceIdentity<*>> {
        val paths = copies?.pathsOf(resource) ?: setOf(emptyList())
        return paths.map { ResourceIdentity<Resource>(resource.toResourceId(), InstancePath(it)) }
    }

    /**
     * The copies of [entry] that run for the row of [variable] in the copy [at]. A variable in the book of the entry is that
     * of the same use, and every use shares one that is outside of it. An entry outside runs for each use of the book.
     */
    fun copiesFor(
        entry: ResourceId,
        variable: ResourceId,
        at: InstancePath,
    ): List<ResourceIdentity<*>> = copiesOf(entry).filter { copies?.follows(entry, it.path.segments, variable, at.segments) != false }

    private fun byVariable(
        type: TypeDefinitionId,
        variable: ValuePath,
    ): Map<ResourceId, List<ResourceId>> =
        entriesOf(type)
            .groupBy { entry -> (read(ValueLocation(resource = entry, path = variable)) as? Ref<*, *>)?.target?.toSkir() }
            .mapNotNull { (followed, entries) -> followed?.let { it to entries } }
            .toMap()

    /**
     * The moment [entry] waits for while [variable] reads as [row], or null when it waits for nothing. It reads this
     * publication alone, so the same row always gives the same moment.
     */
    fun deadline(
        entry: ResourceIdentity<*>,
        variable: ResourceId,
        row: ReadRow,
    ): Instant? =
        read { reads ->
            val at = ValueLocation(resource = entry.resource.toSkir(), path = DeadlineSubscriberFields.deadline.path)
            val environment = environment(reads, path = entry.path)
            when (
                val answer =
                    reads.answerFor(
                        at,
                        readsRows = false,
                        path = entry.path,
                    ) { reads.whole(variable, row, environment, this) }
            ) {
                is Evaluation.Value -> environment.force(answer.value) as Instant?
                is Evaluation.Failed -> error("The deadline of ${nameOf(at.resource)} could not be read: ${answer.reason}")
                Evaluation.NotEvaluated -> error("The deadline of ${nameOf(at.resource)} could not be read: its formula has a problem")
            }
        }

    private val configurations by lazy {
        records.entries.singleOrNull { it.value.configuration.definition == ConfigurationsDefinition.id }?.key
    }

    /** The priority of the copy of the entry [resource] at [path], from the closest configuration that sets it. */
    fun priorityOf(
        resource: ResourceId,
        path: InstancePath,
    ): Int = configurations?.let { read { reads -> reads.read(PriorityOf(it, resource, path)) } } ?: 0

    /** The name a creator gave [resource], or its id when it has none. */
    fun nameOf(resource: ResourceId): String = read { reads -> environment(reads).resourceName(resource.toResourceId()) }

    private val time: (() -> Instant)? = now?.let { { it } }

    /**
     * One run at [now], whose fields roll from [rolls]. It owns its graph and its tracked row callback. Cached publications
     * never retain a transaction view. [toldThen] is what was told of a row at the moment the run is about.
     */
    fun withStoredRows(
        now: Instant?,
        rolls: FormulaRun = FormulaRun.Once,
        toldThen: Map<Place, ToldOverrides?> = emptyMap(),
        stored: RowReader,
    ): ExecutionValues = run(now, rolls, stored, toldThen = toldThen)

    /** The same publication for one run, which reads its rows through [stored] or as [tx] has changed them so far. */
    private fun run(
        now: Instant?,
        rolls: FormulaRun = FormulaRun.Once,
        stored: RowReader? = null,
        tx: ThingTransaction? = null,
        taken: Map<String, DataValue?>? = null,
        toldThen: Map<Place, ToldOverrides?> = emptyMap(),
    ) = ExecutionValues(
        records,
        exports,
        catalog,
        bindings,
        functions,
        typeNames,
        typeExtensions,
        stored,
        tx,
        owners,
        now,
        rolls,
        outputs,
        literals,
        copies,
        taken,
        toldThen,
        publication ?: this,
    )

    fun read(
        at: ValueLocation,
        inputs: Map<String, Any?> = emptyMap(),
        path: InstancePath = InstancePath(),
    ): Any? = read { reads -> answered(reads, at, inputs, path)?.value }

    /** What a read gave and the type it has, which a value saved as evidence needs. */
    private class Answered(
        val type: TypeUse,
        val value: Any?,
    )

    /**
     * What the value at [at] reads as, or null when there is no such place. A place inside what a formula gives is read
     * out of that formula's value.
     */
    private fun answered(
        reads: QueryReads<ValueSource>,
        at: ValueLocation,
        inputs: Map<String, Any?>,
        instance: InstancePath,
    ): Answered? {
        val above = reads.read(FormulaAbove(at))
        if (above != null) return partOf(reads, above.holder, above.declared.held(), above.rest, inputs, instance)
        val (declared, stored) = record(at.resource)?.storedAt(at.resource, at.path, catalog) ?: return null
        val type = declared.held()
        return if (stored.missing()) Answered(type, null) else partOf(reads, at, type, emptyList(), inputs, instance)
    }

    /** The part at [path] of the value of [type] at [at]. */
    private fun partOf(
        reads: QueryReads<ValueSource>,
        at: ValueLocation,
        type: TypeUse,
        path: List<PathSegment>,
        inputs: Map<String, Any?>,
        instance: InstancePath,
    ): Answered? {
        val sites = reads.read(FormulasIn(at))
        val site = sites.firstOrNull { it.holder == at }
        val checked = site?.let { reads.read(CheckFormula(it.at)) }
        if (site?.changes == true) {
            check(checked != null && checked.problems.isEmpty()) { "Invalid changes at $at" }
            return Answered(type, captured(at, site, checked, inputs, instance))
        }
        val context = context(reads, at, contextTypes(reads, sites, inputs.keys), inputs, instance)
        val environment = environment(reads, context, instance)
        val part =
            when (val whole = with(reads) { evaluated(at, context, time, rolls, path = instance) }) {
                is Evaluation.Value -> environment.part(type, whole.value, path, at)
                is Evaluation.Failed -> whole
                Evaluation.NotEvaluated -> Evaluation.NotEvaluated
            }
        return when (part) {
            is Evaluation.Value -> part.value?.let { Answered(it.type, binding(it.type).fromValueAny(it.value, environment)) }
            is Evaluation.Failed -> error("Failed to read ${part.at}: ${part.reason}")
            Evaluation.NotEvaluated -> error("Unavailable value at $at: ${checked?.problems}")
        }
    }

    /** What a Var of this type gives, or this type when it is no Var. */
    private fun TypeUse.held(): TypeUse = if (isVar()) (this as TypeUse.NamedWrapper).value.arguments.first() else this

    private fun captured(
        at: ValueLocation,
        site: FormulaSite,
        checked: CheckedFormula,
        inputs: Map<String, Any?>,
        instance: InstancePath,
    ): Changes {
        val slots = site.given + checked.reads.undeclaredSlots
        val given = slots.filter { it.name in inputs || it.mayBeAbsent }
        val missing = checked.reads.context - given.mapTo(mutableSetOf()) { it.name }
        require(missing.isEmpty()) { "Missing runtime context ${missing.joinToString()}" }
        return captureChanges(at, given, ::binding, instance) { slot, _ -> inputs[slot.name] }
    }

    /** The [inputs] the formulas read at [at] need, of the types [slots] says, as evaluation values. */
    private fun context(
        reads: QueryReads<ValueSource>,
        at: ValueLocation,
        slots: Map<String, TypeUse>,
        inputs: Map<String, Any?>,
        instance: InstancePath,
    ): Map<String, Any?> {
        val environment = environment(reads, path = instance)
        return slots.mapValues { (name, type) ->
            val slot = FunctionParameterUse(name = name, type = type)
            check(name in inputs || slot.mayBeAbsent) { "Missing runtime context $name at $at" }
            with(reads) { slot.readable(binding(type).toValueAny(inputs[name], environment), at, environment) }
        }
    }

    fun observe(
        at: ValueLocation,
        inputs: Map<String, Any?> = emptyMap(),
        path: InstancePath = InstancePath(),
    ): ObservedField {
        val given = read { reads -> answered(reads, at, inputs, path) }
        val answer =
            given?.let {
                val payload = if (it.value == null) DataValue.NULL else binding(it.type).encode(it.value)
                PortableValue(actualType = it.type, payload = payload)
            }
        val context =
            contextTypes(at, inputs.keys).mapValues { (name, type) ->
                val input = inputs[name]
                PortableValue(actualType = type, payload = if (input == null) DataValue.NULL else binding(type).encode(input))
            }
        return ObservedField(given?.value, ExecutionFieldEvidence(at, context, answer, path))
    }

    /** New required context or a changed context schema needs the enclosing rule's current inputs. */
    fun replay(evidence: ExecutionFieldEvidence): ObservedField? {
        val context = contextTypes(evidence.at, evidence.inputs.keys)
        val inputs =
            context.mapValues { (name, type) ->
                val saved = evidence.inputs[name] ?: return null
                if (saved.actualType != type) return null
                val checked = (catalog.resolve(type) as? Resolution.Ready)?.value ?: return null
                val complete = checked.complete(saved.payload) as? CompletenessResult.Complete ?: return null
                binding(type).decode(complete.value)
            }
        return observe(evidence.at, inputs, evidence.path)
    }

    private fun contextTypes(
        at: ValueLocation,
        supplied: Set<String>,
    ): Map<String, TypeUse> =
        read { reads ->
            val holder = reads.read(FormulaAbove(at))?.holder ?: at
            contextTypes(reads, reads.read(FormulasIn(holder)), supplied)
        }

    /** What the formulas of [sites] read of where they run, given the names [supplied] there. */
    private fun contextTypes(
        reads: QueryReads<ValueSource>,
        sites: List<FormulaSite>,
        supplied: Set<String>,
    ): Map<String, TypeUse> =
        with(reads) { sites.slots { slot, used -> slot.name in used || (slot.name == PROTAGONIST_SLOT && slot.name in supplied) } }
            .associate { it.name to it.type }

    fun has(at: ValueLocation): Boolean =
        record(at.resource)?.storedAt(at.resource, at.path, catalog)?.second?.let { !it.missing() } ==
            true

    fun items(at: ValueLocation): List<skirout.editor.v1.type_catalog.ItemId> {
        tailrec fun unwrap(value: DataValue): DataValue = if (value is DataValue.NamedWrapper) unwrap(value.value.payload) else value
        return when (val value = record(at.resource)?.storedAt(at.resource, at.path, catalog)?.second?.let(::unwrap)) {
            is DataValue.ListValueWrapper -> value.value.items.map { it.id }
            is DataValue.SetValueWrapper -> value.value.items.map { it.id }
            is DataValue.MapValueWrapper -> value.value.rows.map { it.id }
            else -> emptyList()
        }
    }

    /** What the formula at [site] was given when its entry ran, from the [inputs] that were captured there. */
    context(_: QueryReads<ValueSource>)
    private fun captured(
        inputs: Map<String, String>,
        site: FormulaSite,
        checked: CheckedChanges,
        environment: SourceEvaluationEnvironment,
    ): Map<String, Any?> {
        val undeclared = checked.formula.reads.undeclaredSlots
        undeclared.forEach {
            require(it.name in inputs || it.mayBeAbsent) { "Nothing was captured for ${it.name}" }
        }
        return (site.given + undeclared).filter { it.name in inputs || it.mayBeAbsent }.associate { slot ->
            val input = inputs[slot.name] ?: return@associate slot.name to null
            val saved = PortableValue.serializer.fromJsonCode(input)
            require(slot.takes(saved.actualType)) { "Changed captured input type ${slot.name}" }
            val checkedType = (catalog.resolve(slot.type) as Resolution.Ready).value
            val complete = checkedType.complete(saved.payload) as? CompletenessResult.Complete
            requireNotNull(complete) { "Invalid captured input ${slot.name}" }
            val binding = binding(slot.type)
            val given = binding.toValueAny(binding.decode(complete.value), environment)
            slot.name to slot.readable(given, site.at, environment)
        }
    }

    @OptIn(GeneratedSdkApi::class)
    fun apply(
        write: ThingTransaction,
        operation: Changes,
    ) = read { reads ->
        // Only changes that a server tried have a seed. Others run here for the first time.
        val tried = operation.seed.isNotEmpty()
        val tx = if (tried) write.seededWith(operation.seed) else write
        val resource = ResourceId(value = operation.resource)
        val path = ValuePath.serializer.fromJsonCode(operation.path)
        val site =
            reads.read(FormulasOf(resource)).singleOrNull { it.holder.path == path && it.changes }
                ?: error("Changes field is unavailable")
        val checked = CheckedChanges(checkNotNull(reads.read(CheckFormula(site.at))))
        val environment = SourceEvaluationEnvironment(reads, path = operation.instance)
        val locals = with(reads) { captured(operation.inputs, site, checked, environment) }
        // A named export can itself name a variable. Its memoized answer is valid only until the next assignment.
        val taken = operation.overridden.mapValues { (_, value) -> value.ifEmpty { null }?.let(DataValue.serializer::fromJsonCode) }
        val view = run(tx.now, tx = tx, taken = taken.takeIf { tried })
        GraphWork.counted(record = {}) { work ->
            val rows =
                StoredVariableRows(this, tx, reads, environment, locals, view.environment(view.graph.pin(work), locals, operation.instance))
            val left =
                checked.applyChanges(tx, rows, rows::now, locals, site.at) {
                    rows.now = view.environment(TrackedGraph<ValueSource>(view).pin(work), locals, operation.instance)
                }
            val types = if (operation.keeps.isEmpty()) emptyMap() else checked.formula.kept()
            types.filterKeys { it in operation.keeps && it in left }.forEach { (name, type) ->
                val value = binding(type).fromValueAny(rows.now.force(left[name]), rows.now)
                if (value != null) tx.keep(name, PortableValue(actualType = type, payload = binding(type).encode(value)))
            }
        }
    }

    private val keeps = ConcurrentHashMap<ResourceId, Set<String>>()

    /** The `let`s in the changes of [entry] that a link of it or an entry after it reads, by name. No other has to go along. */
    fun keepsOf(entry: ResourceId): Set<String> =
        keeps.getOrPut(entry) {
            val names = outputs?.keptNames(entry.chained).orEmpty()
            if (names.isEmpty()) return@getOrPut emptySet()
            val readers = checkNotNull(outputs).after(entry.chained).map { it.resource.toSkir() } + entry
            read { reads ->
                readers
                    .flatMap { reads.read(FormulasOf(it)) }
                    .flatMap { it.formula.references }
                    .filter { it.target?.toSkir() == entry }
                    .mapNotNullTo(linkedSetOf()) { reference -> reference.output?.takeIf { it in names } }
            }
        }

    /** The type of the value the changes of [entry] keep as [name], or null when they keep none. */
    fun keptType(
        entry: ResourceId,
        name: String,
    ): TypeUse? = read { it.read(KeptTypes(entry)) }[name]

    private fun within(tx: ThingTransaction) = run(tx.now, tx = tx)

    /**
     * Refuses [tx] unless every requirement on the variables [writes] changed holds, in the order a creator sees them. The
     * rules read what is stored as all of it leaves that, and no time.
     */
    fun accept(
        tx: ThingTransaction,
        writes: List<StoredWrite>,
    ) = judge(tx, writes) { tx.require(false, it.says) }

    /** Tells [broken] of each requirement that does not hold for [writes], as [accept] reads them. */
    internal fun judge(
        tx: ThingTransaction,
        writes: List<StoredWrite>,
        broken: (BrokenRequirement) -> Unit,
    ) {
        val ruled = writes.filter { it.place.variable()?.let(::hasRequirements) == true }
        if (ruled.isEmpty()) return
        val view = within(tx)
        read { published -> view.read { reads -> ruled.forEach { view.judge(it, published, reads, broken) } } }
    }

    /** Tells [broken] of each rule on [write] that does not hold as this run [reads] it. What [published] checked is used again. */
    private fun judge(
        write: StoredWrite,
        published: QueryReads<ValueSource>,
        reads: QueryReads<ValueSource>,
        broken: (BrokenRequirement) -> Unit,
    ) {
        val variable = checkNotNull(write.place.variable())
        val rules = checkNotNull(requirements(variable))
        val path = copyOf(write.place)
        val environment = environment(reads, path = path)
        val judged = Requirements(published, reads, path) { name -> reads.ruleInput(variable, write, name, environment) }
        items(rules).forEach { rule -> judged.refusal(rules.item(rule))?.let { broken(BrokenRequirement(write.place, rule.value, it)) } }
    }

    private fun Place.variable(): ResourceId? = (declaration as? Declaration.Content)?.resource?.toSkir()

    /**
     * What a rule on [variable] calls [name]. A thing is the value itself, so that it can be compared and its fields read,
     * and before the [write] it is a record of its fields, since the thing has the new ones by now.
     */
    private fun QueryReads<ValueSource>.ruleInput(
        variable: ResourceId,
        write: StoredWrite,
        name: String,
        environment: SourceEvaluationEnvironment,
    ): Any? =
        when (name) {
            KEPT_VALUE -> {
                val holdsOne = holdsOf(variable) is VariableHolds.One
                if (holdsOne) {
                    whole(
                        variable,
                        ReadRow(write.value),
                        environment,
                        this@ExecutionValues,
                    )
                } else {
                    environment.thingValue(write.place)
                }
            }

            PREVIOUS_VALUE -> {
                whole(variable, ReadRow(write.previous), environment, this@ExecutionValues)
            }

            else -> {
                val key = variableKeys(variable.toResourceId()).first { it.name == name }
                keyOf(write.place.thing(), key, environment)
            }
        }

    /**
     * What a formula reads of the whole [row] of [variable]: its one value, or every field of a thing by name. What was not
     * stored is its default as [view] reads it.
     */
    private fun QueryReads<ValueSource>.whole(
        variable: ResourceId,
        row: ReadRow,
        environment: SourceEvaluationEnvironment,
        view: ExecutionValues,
    ): Any? {
        val told = row.told?.values.orEmpty()
        return when (val holds = holdsOf(variable)) {
            is VariableHolds.One -> {
                val overridden = told[holds.id]
                if (overridden != null) {
                    overridden.read().toFormulaValue(holds.type, holds.default, catalog)
                } else {
                    view.filled(variable, row.saved, environment.path)?.let { binding(holds.type).toValueAny(it, environment) }
                }
            }

            is VariableHolds.Things -> {
                val filled = view.filled(variable, row.saved, environment.path) as StoredFields
                RecordValue(
                    fieldsType(variable),
                    holds.fields.associate { field ->
                        val value = told[field.id]?.read() ?: filled.values.getValue(field.id)
                        field.name to value.toFormulaValue(field.type, field.default, catalog)
                    },
                )
            }
        }
    }

    private fun QueryReads<ValueSource>.holdsOf(variable: ResourceId): VariableHolds =
        checkNotNull(read(HoldsOf(variable))) { "${nameOf(variable)} holds nothing" }

    /** The [row] at [place] with the default, as it reads here, of everything in it that was never written. */
    fun filled(
        place: Place,
        row: Any?,
    ): Any? = filled(checkNotNull(place.variable()), row, copyOf(place))

    private fun filled(
        variable: ResourceId,
        row: Any?,
        path: InstancePath,
    ): Any? =
        when (val holds = read { it.holdsOf(variable) }) {
            is VariableHolds.One -> {
                row ?: read(holds.default, path = path)
            }

            is VariableHolds.Things -> {
                val stored = (row as StoredFields?)?.values.orEmpty()
                StoredFields(
                    holds.fields.associate { field ->
                        field.id to
                            (stored[field.id] ?: read(field.default, path = path)?.let(binding(field.type)::encode) ?: DataValue.NULL)
                    },
                )
            }
        }

    /** What an event is given for a change of the row at [place] from [before] to [after]. */
    fun changed(
        place: Place,
        before: ReadRow,
        after: ReadRow,
    ): FollowedValues =
        read { reads ->
            val variable = checkNotNull(place.variable())
            val environment = environment(reads, path = copyOf(place))
            val previous = reads.nativeWhole(variable, before, environment)
            followed(changeType(variable), reads.kept(place, after, environment) + (PREVIOUS_VALUE to previous))
        }

    /** What an event is given once a moment has passed that the [row] at [place] says. */
    fun passed(
        place: Place,
        row: ReadRow,
    ): FollowedValues =
        read { reads ->
            followed(momentType(checkNotNull(place.variable())), reads.kept(place, row, environment(reads, path = copyOf(place))))
        }

    /** Each key of the row at [place], and the value it holds as [row], or the thing whose fields those are. */
    private fun QueryReads<ValueSource>.kept(
        place: Place,
        row: ReadRow,
        environment: SourceEvaluationEnvironment,
    ): Map<String, Any?> {
        val variable = checkNotNull(place.variable())
        val thing = place.thing()
        val value = if (holdsOf(variable) is VariableHolds.One) nativeWhole(variable, row, environment) else thing
        val keys =
            variableKeys(variable.toResourceId()).associate { key ->
                key.name to binding(key.type).fromValueAny(keyOf(thing, key, environment), environment)
            }
        return useOf(variable)?.let { mapOf(it.name to UsedBook<Any?>(copyOf(place))) }.orEmpty() + keys + (KEPT_VALUE to value)
    }

    /** What [whole] gives, as Kotlin holds it. */
    private fun QueryReads<ValueSource>.nativeWhole(
        variable: ResourceId,
        row: ReadRow,
        environment: SourceEvaluationEnvironment,
    ): Any? {
        val type = holdsOf(variable).let { if (it is VariableHolds.One) it.type else fieldsType(variable) }
        return binding(type).fromValueAny(whole(variable, row, environment, this@ExecutionValues), environment)
    }

    /** These [values] of the record [type] for an event and its links. */
    private fun followed(
        type: TypeUse,
        values: Map<String, Any?>,
    ): FollowedValues {
        val fields = (catalog.resolve(type) as Resolution.Ready).value.schema.fields
        val given =
            fields.mapNotNull { field ->
                val value = values[field.key] ?: return@mapNotNull null
                val portable = PortableValue(actualType = field.type, payload = binding(field.type).encode(value))
                field.key to PortableValue.serializer.toJsonCode(portable)
            }
        return FollowedValues(values, given.toMap())
    }

    /**
     * The entries that follow the row at [place], each with the fields whose change starts it, by their ids. Null is every change, as
     * for one that asks about no field.
     */
    fun followers(place: Place): Map<ResourceIdentity<*>, Set<String>?> =
        read { reads ->
            val variable = checkNotNull(place.variable())
            val following = subscribers[variable] ?: return@read emptyMap()
            val fields = (reads.holdsOf(variable) as? VariableHolds.Things)?.fields.orEmpty()
            val found = linkedMapOf<ResourceIdentity<*>, Set<String>?>()
            following.forEach { entry ->
                val starting = if (fields.isEmpty()) null else reads.read(StartingFields(entry))
                val ids = starting?.let { names -> fields.filter { it.name in names }.mapTo(linkedSetOf()) { it.id } }
                copiesFor(entry, variable, copyOf(place)).forEach { found[it] = ids }
            }
            found
        }

    /**
     * The ids of the fields of [variable] that read differently in two rows, which both hold the default of what was not
     * written. A value without fields has no text as its id.
     */
    fun changedFields(
        variable: ResourceId,
        before: ReadRow,
        after: ReadRow,
    ): Set<String> {
        val earlier = asRead(variable, before)
        val later = asRead(variable, after)
        return (earlier.keys + later.keys).filterTo(linkedSetOf()) { earlier[it] != later[it] }
    }

    /** What each field of [variable] reads as in the [row], which holds every default. */
    private fun asRead(
        variable: ResourceId,
        row: ReadRow,
    ): Map<String, DataValue?> {
        val saved =
            when (val holds = read { it.holdsOf(variable) }) {
                is VariableHolds.One -> mapOf(holds.id to row.saved?.let(binding(holds.type)::encode))
                is VariableHolds.Things -> (row.saved as StoredFields).values
            }
        return saved.mapValues { (id, value) ->
            row.told
                ?.values
                ?.get(id)
                ?.read() ?: value
        }
    }

    /**
     * Where the row of the variable is that [place] tells about, or [place] itself when that is one. Null is any other row,
     * and one that is told about with keys its variable has no longer.
     */
    fun rowOfVariable(place: Place): Place? = place.takeIf { it.variable() != null } ?: toldAbout(place)?.takeIf(::hasPresentKeys)

    /** Whether a call given [inputs] can be refused, on any branch. One whose changes are gone is left to the realm. */
    fun canRefuse(inputs: StoredInputs): Boolean =
        inputs.resources.any { hasRequirements(it.toSkir()) } || inputs.changes.any { it != Changes.NONE && canRefuse(it) }

    private fun canRefuse(changes: Changes): Boolean =
        read { reads ->
            val path = ValuePath.serializer.fromJsonCode(changes.path)
            val site = reads.read(FormulasOf(ResourceId(value = changes.resource))).singleOrNull { it.holder.path == path && it.changes }
            val checked = site?.let { reads.read(CheckFormula(it.at)) }?.let(::CheckedChanges) ?: return@read true
            // What overrides made of a variable is missing when something was saved after the changes were tried.
            changes.seed.isNotEmpty() || checked.guarded || checked.drops || checked.writes.any { hasRequirements(it.toSkir()) }
        }

    /** Every variable with a requirement, which can refuse a change of it. */
    val guarded: Set<ResourceId> by lazy { exports.keys.filterTo(linkedSetOf(), ::hasRequirements) }

    /** Every variable whose things a change makes. Such a thing is gone for good once it ends. */
    val made: Set<ResourceId> by lazy { exports.keys.filterTo(linkedSetOf()) { madeBy(it.toResourceId()) != null } }

    private fun hasRequirements(variable: ResourceId): Boolean = requirements(variable)?.let(::items).orEmpty().isNotEmpty()

    /** Adds what this [row] of the variable at [place] points to. */
    internal fun mentions(
        place: Declaration.Content,
        row: DataValue,
        search: MentionSearch,
    ) = when (val holds = read { it.holdsOf(place.resource.toSkir()) }) {
        is VariableHolds.One -> {
            search.row(holds.type, row)
        }

        is VariableHolds.Things -> {
            val stored = row.storedFields().values
            holds.fields.forEach { field -> stored[field.id]?.let { search.field(field, it) } }
        }
    }

    /** Whether the row at [place] has the keys its variable has by now. No formula finds one that is from before a key changed. */
    fun hasPresentKeys(place: Place): Boolean {
        val variable = (place.declaration as? Declaration.Content)?.resource ?: return true
        val path = copyOf(place)
        val isThere = copies?.isCopied(variable.toSkir()) != true || path.segments in checkNotNull(copies).pathsOf(variable.toSkir())
        return isThere && rolesOf(variable, path) == place.keys.keys
    }

    /** Transaction rows retain native Kotlin values; formula representations exist only inside evaluation. */
    fun decode(
        place: Declaration.Content,
        data: DataValue,
    ): Any? =
        when (val holds = read { it.read(HoldsOf(place.resource.toSkir())) }) {
            is VariableHolds.One -> {
                binding(holds.type).decode(complete(holds.type, data))
            }

            is VariableHolds.Things -> {
                data.storedFields().also { stored ->
                    holds.fields.forEach { field -> stored.values[field.id]?.let { complete(field.type, it) } }
                }
            }

            null -> {
                error("The variable ${place.resource.value} holds nothing")
            }
        }

    /** The stored [data] as a [type], which it no longer fits when its creator chose another one after it was written. */
    private fun complete(
        type: TypeUse,
        data: DataValue,
    ): CompleteValue {
        val checked = (catalog.resolve(type) as Resolution.Ready).value
        return requireNotNull(checked.complete(data) as? CompletenessResult.Complete) { INVALID_ROW }.value
    }

    fun encode(
        place: Declaration.Content,
        value: Any,
    ): DataValue =
        if (value is StoredFields) {
            DataValue.record(value.values)
        } else {
            read { reads -> binding(checkNotNull(reads.read(NamedAs(place.resource.toSkir())))).encode(value) }
        }
}

/** The requirement called [rule] on the variable of the row at [place] does not hold, for which it [says] why. */
data class BrokenRequirement(
    val place: Place,
    val rule: String,
    val says: String,
)

/** When an entry runs, and the same as it was [written], which is equal for two publications that say the same. */
class PublishedSchedule(
    val recurrence: Recurrence,
    val written: String,
)

/**
 * Whether a value captured as a [saved] type can be read through this slot. A publication made in between can have changed
 * how sure a chain is to bring an output along, and then the value itself says whether it still fits.
 */
private fun FunctionParameterUse.takes(saved: TypeUse): Boolean =
    if (isDeclared) saved == type else saved.withoutNull() == type.withoutNull()

private fun TypeUse.withoutNull(): TypeUse = (this as? TypeUse.NullableWrapper)?.value?.value ?: this

private fun DataValue.missing() = this == DataValue.NULL || this == DataValue.UNFILLED

/** Freeze typed context once. Both hosts leave stored references for the realm to read during each attempt. */
fun captureChanges(
    at: ValueLocation,
    context: List<FunctionParameterUse>,
    binding: (TypeUse) -> NativeBinding<*>,
    instance: InstancePath = InstancePath(),
    input: (FunctionParameterUse, NativeBinding<*>) -> Any?,
): Changes {
    val inputs =
        context.associate { slot ->
            @Suppress("UNCHECKED_CAST")
            val codec = binding(slot.type) as NativeBinding<Any>
            val value = input(slot, codec)
            val saved = PortableValue(actualType = slot.type, payload = if (value == null) DataValue.NULL else codec.encode(value))
            slot.name to PortableValue.serializer.toJsonCode(saved)
        }
    return Changes(at.resource.value, ValuePath.serializer.toJsonCode(at.path), inputs, instance)
}

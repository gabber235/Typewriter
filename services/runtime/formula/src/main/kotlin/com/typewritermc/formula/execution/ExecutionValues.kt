package com.typewritermc.formula.execution

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.item
import com.typewritermc.authoring.root
import com.typewritermc.discovery.LiteralNames
import com.typewritermc.discovery.ReportedKey
import com.typewritermc.events.CalendarSubscriberDefinition
import com.typewritermc.events.CalendarSubscriberFields
import com.typewritermc.events.DeadlineSubscriberDefinition
import com.typewritermc.events.DeadlineSubscriberFields
import com.typewritermc.events.VariableSubscriberDefinition
import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.chain.FormulaPlace
import com.typewritermc.formula.chain.PublishedOutputs
import com.typewritermc.formula.chain.parameters
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.CheckedChanges
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.check.isDeclared
import com.typewritermc.formula.check.mayBeAbsent
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FieldBinding
import com.typewritermc.formula.eval.VariableBinding
import com.typewritermc.formula.eval.VariableRows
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
import com.typewritermc.formula.values.NamedAs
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
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.KeyValue
import com.typewritermc.stored.ONLY_KEY
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Settable
import com.typewritermc.stored.StoredInputs
import com.typewritermc.stored.StoredWrite
import com.typewritermc.time.Recurrence
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.Ref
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
    private val rowReader: ((skirout.editor.v1.stored.StoredPlace) -> DataValue?)? = null,
    private val transaction: GuardedTransaction? = null,
    private val owners: Map<ResourceId, ResourceId> = emptyMap(),
    /** When this run evaluates; without it, a formula that reads the clock has no answer. */
    val now: Instant? = null,
    /** What the fields read here roll from. */
    private val rolls: FormulaRun = FormulaRun.Once,
    /** What chains carry through this publication; without it, no formula reads the output of an entry. */
    val outputs: PublishedOutputs? = null,
    override val literals: LiteralNames = LiteralNames.NONE,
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

    private val graph = TrackedGraph<ValueSource>(this)

    override fun values(reads: QueryReads<ValueSource>) = this

    override val hasStoredValues: Boolean get() = rowReader != null || transaction != null

    override fun storedRow(query: skirout.editor.v1.stored.StoredPlace): DataValue? =
        checkNotNull(rowReader) {
            "Stored values require a runtime view"
        }(query)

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
    ) = SourceEvaluationEnvironment(reads, context, time, run = rolls)

    /** The entries that run for each change of a variable, by that variable. */
    val subscribers: Map<ResourceId, List<ResourceId>> by lazy {
        byVariable(VariableSubscriberDefinition.id, VariableSubscriberFields.variable.path)
    }

    /** The entries that wait for a moment a variable says, by that variable. */
    val waiting: Map<ResourceId, List<ResourceId>> by lazy {
        byVariable(DeadlineSubscriberDefinition.id, DeadlineSubscriberFields.variable.path)
    }

    /** The schedule of each entry that has one. One that cannot be read fails only for whoever asks for it. */
    val calendars: Map<ResourceId, Lazy<PublishedSchedule>> by lazy {
        entriesOf(CalendarSubscriberDefinition.id).associateWith { entry -> lazy { schedule(entry) } }
    }

    private fun schedule(entry: ResourceId): PublishedSchedule {
        val at = ValueLocation(resource = entry, path = CalendarSubscriberFields.schedule.path)
        val recurrence = checkNotNull(read(at) as? Recurrence) { "${nameOf(entry)} has no schedule" }
        return PublishedSchedule(recurrence, DataValue.serializer.toJsonCode((value(at) as Availability.Available).value))
    }

    private fun entriesOf(type: TypeDefinitionId): List<ResourceId> =
        records.filterValues { catalog.isNominalSubtype(it.configuration.definition, type) }.keys.sortedBy { it.value }

    private fun byVariable(
        type: TypeDefinitionId,
        variable: ValuePath,
    ): Map<ResourceId, List<ResourceId>> =
        entriesOf(type)
            .groupBy { entry -> (read(ValueLocation(resource = entry, path = variable)) as? Ref<*, *>)?.target?.toSkir() }
            .mapNotNull { (followed, entries) -> followed?.let { it to entries } }
            .toMap()

    /**
     * The moment [entry] waits for while [variable] holds [value], or null when it waits for nothing. It reads this
     * publication alone, so the same value always gives the same moment.
     */
    fun deadline(
        entry: ResourceId,
        variable: ResourceId,
        value: Any,
    ): Instant? =
        read { reads ->
            val at = ValueLocation(resource = entry, path = DeadlineSubscriberFields.deadline.path)
            val environment = environment(reads)
            when (val answer = reads.answerFor(at) { reads.whole(variable, value, environment, this) }) {
                is Evaluation.Value -> environment.force(answer.value) as Instant?
                is Evaluation.Failed -> error("The deadline of ${nameOf(entry)} could not be read: ${answer.reason}")
                Evaluation.NotEvaluated -> error("The deadline of ${nameOf(entry)} could not be read: its formula has a problem")
            }
        }

    /** The name a creator gave [resource], or its id when it has none. */
    fun nameOf(resource: ResourceId): String = read { reads -> environment(reads).resourceName(resource.toResourceId()) }

    private val time: (() -> Instant)? = now?.let { { it } }

    /**
     * One run at [now], whose fields roll from [rolls]. It owns its graph and its tracked row callback. Cached publications
     * never retain a transaction view.
     */
    fun withStoredRows(
        now: Instant?,
        rolls: FormulaRun = FormulaRun.Once,
        read: (skirout.editor.v1.stored.StoredPlace) -> DataValue?,
    ): ExecutionValues = run(now, rolls, rows = read)

    /** The same publication for one run, which reads its rows through [rows] or as [tx] has changed them so far. */
    private fun run(
        now: Instant?,
        rolls: FormulaRun = FormulaRun.Once,
        rows: ((skirout.editor.v1.stored.StoredPlace) -> DataValue?)? = null,
        tx: GuardedTransaction? = null,
    ) = ExecutionValues(
        records,
        exports,
        catalog,
        bindings,
        functions,
        typeNames,
        typeExtensions,
        rows,
        tx,
        owners,
        now,
        rolls,
        outputs,
        literals,
    )

    fun read(
        at: ValueLocation,
        inputs: Map<String, Any?> = emptyMap(),
    ): Any? = read { reads -> answered(reads, at, inputs)?.value }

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
    ): Answered? {
        val above = reads.read(FormulaAbove(at))
        if (above != null) return partOf(reads, above.holder, above.declared.held(), above.rest, inputs)
        val (declared, stored) = record(at.resource)?.storedAt(at.resource, at.path, catalog) ?: return null
        val type = declared.held()
        return if (stored.missing()) Answered(type, null) else partOf(reads, at, type, emptyList(), inputs)
    }

    /** The part at [path] of the value of [type] at [at]. */
    private fun partOf(
        reads: QueryReads<ValueSource>,
        at: ValueLocation,
        type: TypeUse,
        path: List<PathSegment>,
        inputs: Map<String, Any?>,
    ): Answered? {
        val sites = reads.read(FormulasIn(at))
        val site = sites.firstOrNull { it.holder == at }
        val checked = site?.let { reads.read(CheckFormula(it.at)) }
        if (site?.changes == true) {
            check(checked != null && checked.problems.isEmpty()) { "Invalid changes at $at" }
            return Answered(type, captured(at, site, checked, inputs))
        }
        val context = context(reads, at, contextTypes(reads, sites, inputs.keys), inputs)
        val environment = environment(reads, context)
        val part =
            when (val whole = with(reads) { evaluated(at, context, time, rolls) }) {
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
    ): Changes {
        val slots = site.given + checked.reads.undeclaredSlots
        val given = slots.filter { it.name in inputs || it.mayBeAbsent }
        val missing = checked.reads.context - given.mapTo(mutableSetOf()) { it.name }
        require(missing.isEmpty()) { "Missing runtime context ${missing.joinToString()}" }
        return captureChanges(at, given, ::binding) { slot, _ -> inputs[slot.name] }
    }

    /** The [inputs] the formulas read at [at] need, of the types [slots] says, as evaluation values. */
    private fun context(
        reads: QueryReads<ValueSource>,
        at: ValueLocation,
        slots: Map<String, TypeUse>,
        inputs: Map<String, Any?>,
    ): Map<String, Any?> {
        val environment = environment(reads)
        return slots.mapValues { (name, type) ->
            val slot = FunctionParameterUse(name = name, type = type)
            check(name in inputs || slot.mayBeAbsent) { "Missing runtime context $name at $at" }
            with(reads) { slot.readable(binding(type).toValueAny(inputs[name], environment), at, environment) }
        }
    }

    fun observe(
        at: ValueLocation,
        inputs: Map<String, Any?> = emptyMap(),
    ): ObservedField {
        val given = read { reads -> answered(reads, at, inputs) }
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
        return ObservedField(given?.value, ExecutionFieldEvidence(at, context, answer))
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
        return observe(evidence.at, inputs)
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
        with(reads) { sites.slots { slot, used -> slot.name in used || (slot.name == "protagonist" && slot.name in supplied) } }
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

    @OptIn(GeneratedSdkApi::class)
    fun apply(
        tx: GuardedTransaction,
        operation: Changes,
    ) = read { reads ->
        val resource = ResourceId(value = operation.resource)
        val path = ValuePath.serializer.fromJsonCode(operation.path)
        val site =
            reads.read(FormulasOf(resource)).singleOrNull { it.holder.path == path && it.changes }
                ?: error("Changes field is unavailable")
        val checked = CheckedChanges(checkNotNull(reads.read(CheckFormula(site.at))))
        val environment = SourceEvaluationEnvironment(reads)
        val undeclared = checked.formula.reads.undeclaredSlots
        val slots = site.given + undeclared
        undeclared.forEach {
            require(it.name in operation.inputs || it.mayBeAbsent) { "Nothing was captured for ${it.name}" }
        }
        val locals =
            slots.filter { it.name in operation.inputs || it.mayBeAbsent }.associate { slot ->
                val input = operation.inputs[slot.name] ?: return@associate slot.name to null
                val saved = PortableValue.serializer.fromJsonCode(input)
                require(slot.takes(saved.actualType)) { "Changed captured input type ${slot.name}" }
                val checkedType = (catalog.resolve(slot.type) as Resolution.Ready).value
                val complete = checkedType.complete(saved.payload) as? CompletenessResult.Complete
                requireNotNull(complete) { "Invalid captured input ${slot.name}" }
                val binding = binding(slot.type)
                val given = binding.toValueAny(binding.decode(complete.value), environment)
                slot.name to with(reads) { slot.readable(given, site.at, environment) }
            }
        // A named export can itself name a variable. Its memoized answer is valid only until the next assignment.
        val view = within(tx)
        GraphWork.counted(record = {}) { work ->
            var snapshot = view.environment(view.graph.pin(work), locals)
            val rows =
                object : VariableRows {
                    override fun row(
                        variable: com.typewritermc.types.ResourceId,
                        keys: Map<String, Any?>,
                    ): VariableBinding? {
                        val holds = reads.read(HoldsOf(variable.toSkir())) as? VariableHolds.One ?: return null
                        val place = variablePlace(variable, locals + keys, environment)
                        val codec = binding(holds.type)
                        return VariableBinding(
                            Settable(place) { place.keys },
                            toFormula = { codec.toValueAny(it, snapshot) },
                            toNative = { requireNotNull(codec.fromValueAny(snapshot.force(it), snapshot)) },
                        ) { snapshot.exported(variable, keys) }
                    }

                    override fun field(
                        variable: com.typewritermc.types.ResourceId,
                        thing: Any,
                        name: String,
                    ): FieldBinding? {
                        val field = environment.field(variable, name) ?: return null
                        val place = rowOf(environment.thing(variable, thing))
                        val codec = binding(field.type)
                        return FieldBinding(
                            Settable(place) { place.keys },
                            field.id,
                            toFormula = { it.toFormulaValue(field.type, field.default, catalog) },
                            toStored = { value ->
                                codec.fromValueAny(snapshot.force(value), snapshot)?.let(codec::encode) ?: DataValue.NULL
                            },
                        ) { snapshot.default(field) }
                    }
                }
            checked.applyChanges(tx, rows, { snapshot }, locals, site.at) {
                snapshot = view.environment(TrackedGraph<ValueSource>(view).pin(work), locals)
            }
        }
    }

    private fun within(tx: GuardedTransaction) = run(tx.now, tx = tx)

    /**
     * Refuses [tx] unless every requirement on the variable [write] changed holds, in the order a creator sees them. The
     * rules read this publication alone, without rows and without a time, so they answer the same on every host.
     */
    fun accept(
        tx: GuardedTransaction,
        write: StoredWrite,
    ) {
        val variable = (write.place.declaration as? Declaration.Content)?.resource?.toSkir() ?: return
        val rules = requirements(variable) ?: return
        val items = items(rules)
        if (items.isEmpty()) return
        val view = within(tx)
        read { reads ->
            val environment = environment(reads)
            val judged = Requirements(reads) { name -> reads.whole(variable, write.input(name), environment, view) }
            items.forEach { rule -> judged.refusal(rules.item(rule))?.let { tx.require(false, it) } }
        }
    }

    /**
     * What a formula reads of the whole [row] of [variable]: its one value, or every field of a thing by name. What was not
     * stored is its default as [view] reads it.
     */
    private fun QueryReads<ValueSource>.whole(
        variable: ResourceId,
        row: Any?,
        environment: SourceEvaluationEnvironment,
        view: ExecutionValues,
    ): Any? =
        when (val holds = holdsOf(variable)) {
            is VariableHolds.One -> {
                view.filled(variable, row)?.let { binding(holds.type).toValueAny(it, environment) }
            }

            is VariableHolds.Things -> {
                val filled = view.filled(variable, row) as StoredFields
                RecordValue(
                    fieldsType(variable),
                    holds.fields.associate { it.name to filled.values.getValue(it.id).toFormulaValue(it.type, it.default, catalog) },
                )
            }
        }

    private fun QueryReads<ValueSource>.holdsOf(variable: ResourceId): VariableHolds =
        checkNotNull(read(HoldsOf(variable))) { "${nameOf(variable)} holds nothing" }

    /** The [row] of [variable] with the default, as it reads here, of everything in it that was never written. */
    fun filled(
        variable: ResourceId,
        row: Any?,
    ): Any? =
        when (val holds = read { it.holdsOf(variable) }) {
            is VariableHolds.One -> {
                row ?: read(holds.default)
            }

            is VariableHolds.Things -> {
                val stored = (row as StoredFields?)?.values.orEmpty()
                StoredFields(
                    holds.fields.associate { field ->
                        field.id to (stored[field.id] ?: read(field.default)?.let(binding(field.type)::encode) ?: DataValue.NULL)
                    },
                )
            }
        }

    /** What an entry that follows [variable] is given for this [row]: its one value, or every field of a thing by name. */
    fun given(
        variable: ResourceId,
        row: Any?,
    ): Any? =
        read { reads ->
            val environment = environment(reads)
            val type = reads.holdsOf(variable).let { if (it is VariableHolds.One) it.type else fieldsType(variable) }
            binding(type).fromValueAny(reads.whole(variable, row, environment, this), environment)
        }

    /** Whether a call given [inputs] can be refused, on any branch. One whose changes are gone is left to the realm. */
    fun canRefuse(inputs: StoredInputs): Boolean =
        inputs.resources.any { hasRequirements(it.toSkir()) } || inputs.changes.any { it != Changes.NONE && canRefuse(it) }

    private fun canRefuse(changes: Changes): Boolean =
        read { reads ->
            val path = ValuePath.serializer.fromJsonCode(changes.path)
            val site = reads.read(FormulasOf(ResourceId(value = changes.resource))).singleOrNull { it.holder.path == path && it.changes }
            val checked = site?.let { reads.read(CheckFormula(it.at)) }?.let(::CheckedChanges) ?: return@read true
            checked.guarded || checked.writes.any { hasRequirements(it.toSkir()) }
        }

    private fun hasRequirements(variable: ResourceId): Boolean = requirements(variable)?.let(::items).orEmpty().isNotEmpty()

    /** Transaction rows retain native Kotlin values; formula representations exist only inside evaluation. */
    fun decode(
        place: Declaration.Content,
        data: DataValue,
    ): Any? =
        read { reads ->
            val type =
                when (val holds = reads.read(HoldsOf(place.resource.toSkir()))) {
                    is VariableHolds.One -> holds.type
                    is VariableHolds.Things -> return@read data.storedFields()
                    null -> error("The variable ${place.resource.value} holds nothing")
                }
            val checked = (catalog.resolve(type) as Resolution.Ready).value
            val complete = checked.complete(data) as? CompletenessResult.Complete
            binding(type).decode(requireNotNull(complete) { "Invalid stored variable value" }.value)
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

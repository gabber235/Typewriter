package com.typewritermc.formula.execution

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.item
import com.typewritermc.authoring.root
import com.typewritermc.events.CalendarSubscriberDefinition
import com.typewritermc.events.CalendarSubscriberFields
import com.typewritermc.events.DeadlineSubscriberDefinition
import com.typewritermc.events.DeadlineSubscriberFields
import com.typewritermc.events.VariableSubscriberDefinition
import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.CheckedChanges
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.VariableBinding
import com.typewritermc.formula.eval.applyChanges
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.NamedAs
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.evaluated
import com.typewritermc.formula.values.isVar
import com.typewritermc.formula.values.orThrowDependency
import com.typewritermc.formula.values.storedAt
import com.typewritermc.identity.Identity
import com.typewritermc.identity.InstancePath
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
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
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import com.typewritermc.types.use
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.ScalarKind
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
            val type = checkNotNull(reads.read(NamedAs(variable)))
            val at = ValueLocation(resource = entry, path = DeadlineSubscriberFields.deadline.path)
            val environment = environment(reads)
            when (val answer = reads.answerFor(at) { binding(type).toValueAny(value, environment) }) {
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
    ) = ExecutionValues(records, exports, catalog, bindings, functions, typeNames, typeExtensions, rows, tx, owners, now, rolls)

    fun read(
        at: ValueLocation,
        inputs: Map<String, Any?> = emptyMap(),
    ): Any? =
        read { reads ->
            val (declared, stored) = record(at.resource)?.storedAt(at.resource, at.path, catalog) ?: return@read null
            if (stored.missing()) return@read null
            val site = reads.read(FormulasOf(at.resource)).firstOrNull { it.holder == at }
            val checked = site?.let { reads.read(CheckFormula(it.at)) }
            if (site?.changes == true) {
                check(checked != null && checked.problems.isEmpty()) { "Invalid changes at $at" }
                val given = site.expected.context.filter { it.name in inputs }
                val missing = checked.reads.context - given.mapTo(mutableSetOf()) { it.name }
                require(missing.isEmpty()) { "Missing runtime context ${missing.joinToString()}" }
                return@read captureChanges(at, given, ::binding) { slot, _ -> inputs[slot.name] }
            }
            val environment = environment(reads)
            val context = context(at, site, checked, inputs, environment)
            when (val result = with(reads) { evaluated(at, context, time, rolls) }) {
                is Evaluation.Value -> {
                    val held = if (declared.isVar()) (declared as TypeUse.NamedWrapper).value.arguments.first() else declared
                    binding(held).fromValueAny(environment.force(result.value), environment)
                }

                is Evaluation.Failed -> {
                    error("Failed to read $at: ${result.reason}")
                }

                Evaluation.NotEvaluated -> {
                    error("Unavailable value at $at: ${checked?.problems}")
                }
            }
        }

    /** The [inputs] the formula of [site] reads, as evaluation values. */
    private fun context(
        at: ValueLocation,
        site: FormulaSite?,
        checked: CheckedFormula?,
        inputs: Map<String, Any?>,
        environment: SourceEvaluationEnvironment,
    ): Map<String, Any?> =
        site
            ?.expected
            ?.context
            .orEmpty()
            .filter {
                it.name in checked?.reads?.context.orEmpty() ||
                    (it.name == "protagonist" && it.name in inputs)
            }.associate { slot ->
                check(slot.name in inputs) { "Missing runtime context ${slot.name} at $at" }
                slot.name to binding(slot.type).toValueAny(inputs[slot.name], environment)
            }

    fun observe(
        at: ValueLocation,
        inputs: Map<String, Any?> = emptyMap(),
    ): ObservedField {
        val value = read(at, inputs)
        val declared = record(at.resource)?.storedAt(at.resource, at.path, catalog)?.first
        val type = if (declared?.isVar() == true) (declared as TypeUse.NamedWrapper).value.arguments.first() else declared
        val answer =
            type?.let {
                PortableValue(
                    actualType = it,
                    payload =
                        if (value ==
                            null
                        ) {
                            DataValue.NULL
                        } else {
                            binding(it).encode(value)
                        },
                )
            }
        val context =
            contextTypes(at, inputs.keys).mapValues { (name, type) ->
                val input = inputs[name]
                PortableValue(actualType = type, payload = if (input == null) DataValue.NULL else binding(type).encode(input))
            }
        return ObservedField(value, ExecutionFieldEvidence(at, context, answer))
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
            val site = reads.read(FormulasOf(at.resource)).firstOrNull { it.holder == at }
            val checked = site?.let { reads.read(CheckFormula(it.at)) }
            site
                ?.expected
                ?.context
                .orEmpty()
                .filter {
                    it.name in checked?.reads?.context.orEmpty() || (it.name == "protagonist" && it.name in supplied)
                }.associate { it.name to it.type }
        }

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
        val locals =
            site.expected.context.filter { it.name in operation.inputs }.associate { slot ->
                val input = operation.inputs.getValue(slot.name)
                val saved = PortableValue.serializer.fromJsonCode(input)
                require(saved.actualType == slot.type) { "Changed captured input type ${slot.name}" }
                val checkedType = (catalog.resolve(slot.type) as Resolution.Ready).value
                val complete = checkedType.complete(saved.payload) as? CompletenessResult.Complete
                requireNotNull(complete) { "Invalid captured input ${slot.name}" }
                val binding = binding(slot.type)
                slot.name to binding.toValueAny(binding.decode(complete.value), environment)
            }
        // A named export can itself name a variable. Its memoized answer is valid only until the next assignment.
        val view = within(tx)
        GraphWork.counted(record = {}) { work ->
            var snapshot = view.environment(view.graph.pin(work), locals)
            val targets =
                site.formula.references.mapNotNull { it.target }.distinct().filter { writable(it.toSkir()) }.associateWith { id ->
                    val at = checkNotNull(export(id.toSkir()))
                    val place = variablePlace(id, at.path, locals, environment)
                    val codec = binding(checkNotNull(reads.read(NamedAs(id.toSkir()))))
                    VariableBinding(
                        Settable(place) { place.keys },
                        toFormula = { codec.toValueAny(it, snapshot) },
                        toNative = { requireNotNull(codec.fromValueAny(snapshot.force(it), snapshot)) },
                    ) { snapshot.exported(id) }
                }
            checked.applyChanges(tx, targets, { snapshot }, locals, site.at) {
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
        val default by lazy { within(tx).read(checkNotNull(export(variable))) }
        read { reads ->
            val type = checkNotNull(reads.read(NamedAs(variable)))
            val environment = environment(reads)
            val judged = Requirements(reads) { name -> (write.input(name) ?: default)?.let { binding(type).toValueAny(it, environment) } }
            items.forEach { rule -> judged.refusal(rules.item(rule))?.let { tx.require(false, it) } }
        }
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
            val type = checkNotNull(reads.read(NamedAs(place.resource.toSkir())))
            val checked = (catalog.resolve(type) as Resolution.Ready).value
            val complete = checked.complete(data) as? CompletenessResult.Complete
            binding(type).decode(requireNotNull(complete) { "Invalid stored variable value" }.value)
        }

    fun encode(
        place: Declaration.Content,
        value: Any,
    ): DataValue =
        read { reads ->
            val binding = binding(checkNotNull(reads.read(NamedAs(place.resource.toSkir()))))
            binding.encode(value)
        }
}

/** When an entry runs, and the same as it was [written], which is equal for two publications that say the same. */
class PublishedSchedule(
    val recurrence: Recurrence,
    val written: String,
)

/** Both prediction and ordinary formula reads resolve the declaration's K from the same lexical inputs. */
internal fun ValueReads.variablePlace(
    id: com.typewritermc.types.ResourceId,
    path: ValuePath,
    inputs: Map<String, Any?>,
    environment: SourceEvaluationEnvironment,
): Place {
    val keys =
        variableContext(id).mapValues { (role, expected) ->
            val binding = bindings.bind((catalog.resolve(expected) as Resolution.Ready).value)
            val value = requireNotNull(inputs[role]) { "Missing variable key $role" }
            variableOwner(binding.fromValueAny(value, environment))
        }
    return Place(Declaration.Content(id, path), keys, ValuePath.root)
}

/** The same typed key roles drive source checking and runtime address construction. */
internal fun ValueReads.variableContext(id: com.typewritermc.types.ResourceId): Map<String, TypeUse> {
    val type =
        requireNotNull(record(id.toSkir()))
            .configuration.arguments
            .single { it.parameter == 0 }
            .type
    if (type == ScalarKind.UNIT.use) return emptyMap()
    val resolved = (catalog.resolve(type) as Resolution.Ready).value
    val native = bindings.bind(resolved).nativeClass
    return when {
        native != null && (Identity::class.java.isAssignableFrom(native.java) || native == Set::class) -> {
            mapOf(requireNotNull(native.simpleName).replaceFirstChar { it.lowercase() } to type)
        }

        else -> {
            resolved.schema.fields.associate { it.key to it.type }.also {
                require(it.isNotEmpty()) { "Invalid variable key type" }
            }
        }
    }
}

private fun variableOwner(value: Any?): Owner =
    when (value) {
        is Identity -> Owner.One(value)
        is Set<*> -> Owner.Group(value.mapTo(linkedSetOf()) { it as Identity })
        else -> error("A variable key must be an identity or set of identities")
    }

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

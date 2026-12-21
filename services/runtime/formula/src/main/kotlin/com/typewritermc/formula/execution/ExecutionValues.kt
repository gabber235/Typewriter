package com.typewritermc.formula.execution

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.root
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.CheckedChanges
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.eval.VariableBinding
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.values.isVar
import com.typewritermc.identity.Protagonist
import com.typewritermc.formula.eval.applyChanges
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.Evaluate
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.NamedAs
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.orThrowDependency
import com.typewritermc.formula.values.storedAt
import com.typewritermc.formula.values.toFormulaValue
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.identity.Identity
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.ScalarKind
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Settable
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** An immutable publication. Only checked expressions and published defaults are cached across submissions. */
class ExecutionValues(
    override val records: Map<ResourceId, AuthoringRecord>,
    val exports: Map<ResourceId, ValuePath>,
    override val catalog: CheckedCatalog,
    override val bindings: NativeBindingRegistry,
    override val functions: Map<String, List<FormulaFunction>>,
    override val typeNames: Map<String, List<CatalogType>>,
    override val typeExtensions: Set<ExtensionName>,
    val variables: Set<ResourceId> = emptySet(),
    private val rowReader: ((skirout.editor.v1.stored.StoredPlace) -> DataValue?)? = null,
) : ValueSource, ValueReads {
    private val graph = TrackedGraph<ValueSource>(this)

    override fun values(reads: QueryReads<ValueSource>) = this
    override fun writable(resource: ResourceId) = resource in variables
    override fun storedRow(query: skirout.editor.v1.stored.StoredPlace): DataValue? = checkNotNull(rowReader) { "Stored values require a runtime view" }(query)
    override fun record(resource: ResourceId) = records[resource]
    override fun resourceType(resource: ResourceId) = record(resource)?.let { catalog.completeTypeOf(resource, it.configuration) }
    override fun names(at: ValueLocation, name: String) = emptyList<ResourceId>()
    override fun export(resource: ResourceId) = exports[resource]?.let { ValueLocation(resource = resource, path = it) }
    override fun value(at: ValueLocation): Availability<DataValue> =
        record(at.resource)?.storedAt(at.resource, at.path, catalog)?.second?.let { Availability.Available(it) }
            ?: Availability.Unavailable(listOf(at))

    private fun <T> read(block: (QueryReads<ValueSource>) -> T): T = GraphWork.counted(record = {}) { block(graph.pin(it)) }

    @Suppress("UNCHECKED_CAST")
    private fun binding(type: TypeUse) = bindings.bind((catalog.resolve(type) as Resolution.Ready).value) as NativeBinding<Any>

    /** A run owns its graph and its tracked row callback. Cached publications never retain a transaction view. */
    fun withStoredRows(read: (skirout.editor.v1.stored.StoredPlace) -> DataValue?): ExecutionValues =
        ExecutionValues(records, exports, catalog, bindings, functions, typeNames, typeExtensions, variables, read)

    fun read(at: ValueLocation, inputs: Map<String, Any?> = emptyMap()): Any? = read { reads ->
        val (declared, stored) = record(at.resource)?.storedAt(at.resource, at.path, catalog) ?: return@read null
        if (stored == DataValue.NULL || stored == DataValue.UNFILLED) return@read null
        val site = reads.read(FormulasOf(at.resource)).firstOrNull { it.holder == at }
        val checked = site?.let { reads.read(CheckFormula(it.at)) }
        if (site?.changes == true) {
            check(checked != null && checked.problems.isEmpty()) { "Invalid changes at $at" }
            return@read Changes(at.resource.value, ValuePath.serializer.toJsonCode(at.path), inputs["protagonist"] as? Protagonist, "require" in checked.reads.providers)
        }
        val environment = SourceEvaluationEnvironment(reads)
        val context = site?.expected?.context.orEmpty().filter { it.name in checked?.reads?.context.orEmpty() || it.name == "protagonist" && it.name in inputs }
            .associate { slot ->
                check(slot.name in inputs) { "Missing runtime context ${slot.name} at $at" }
                slot.name to binding(slot.type).toValueAny(inputs[slot.name], environment)
            }
        when (val result = reads.read(Evaluate(at, context))) {
            is Evaluation.Value -> {
                val held = if (declared.isVar()) (declared as TypeUse.NamedWrapper).value.arguments.first() else declared
                binding(held).fromValueAny(environment.force(result.value), environment)
            }
            is Evaluation.Failed -> error("Failed to read $at: ${result.reason}")
            Evaluation.NotEvaluated -> error("Unavailable value at $at: ${checked?.problems}")
        }
    }

    fun has(at: ValueLocation): Boolean = record(at.resource)?.storedAt(at.resource, at.path, catalog)?.second?.let { it != DataValue.NULL && it != DataValue.UNFILLED } == true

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
    fun apply(tx: GuardedTransaction, operation: Changes) = read { reads ->
        val resource = ResourceId(value = operation.resource)
        val path = ValuePath.serializer.fromJsonCode(operation.path)
        val site = reads.read(FormulasOf(resource)).singleOrNull { it.holder.path == path && it.changes }
            ?: error("Changes field is unavailable")
        val checked = CheckedChanges(checkNotNull(reads.read(CheckFormula(site.at))))
        val environment = SourceEvaluationEnvironment(reads)
        val locals = site.expected.context.associate { slot ->
            require(slot.name == "protagonist") { "Missing captured input ${slot.name}" }
            slot.name to binding(slot.type).toValueAny(requireNotNull(operation.protagonist), environment)
        }
        val variables = site.formula.references.mapNotNull { it.target }.distinct().filter { writable(it.toSkir()) }.associateWith { id ->
            val at = checkNotNull(export(id.toSkir()))
            val place = variablePlace(id, at.path, locals, environment)
            VariableBinding(Settable(place) { place.keys }, reads.read(Evaluate(at)).orThrowDependency(at))
        }
        checked.applyChanges(tx, variables, environment, locals, site.at)
    }

    fun decode(place: Declaration.Content, data: DataValue): Any? = read { reads ->
        val at = checkNotNull(export(place.resource.toSkir()))
        data.toFormulaValue(checkNotNull(reads.read(NamedAs(at.resource))), at, catalog)
    }

    fun encode(place: Declaration.Content, value: Any): DataValue = read { reads ->
        val binding = binding(checkNotNull(reads.read(NamedAs(place.resource.toSkir()))))
        binding.encode(requireNotNull(binding.fromValueAny(value, SourceEvaluationEnvironment(reads))))
    }
}

/** Both prediction and ordinary formula reads resolve the declaration's K from the same lexical inputs. */
internal fun ValueReads.variablePlace(
    id: com.typewritermc.types.ResourceId,
    path: ValuePath,
    inputs: Map<String, Any?>,
    environment: SourceEvaluationEnvironment,
): Place {
    val type = requireNotNull(record(id.toSkir())).configuration.arguments.single { it.parameter == 0 }.type
    val declaration = Declaration.Content(id, path)
    if (type == ScalarKind.UNIT.use) return Place(declaration, emptyMap(), ValuePath.root)
    val resolved = (catalog.resolve(type) as Resolution.Ready).value
    fun key(value: Any?): Owner = when (value) {
        is Identity -> Owner.One(value)
        is Set<*> -> Owner.Group(value.mapTo(linkedSetOf()) { it as Identity })
        else -> error("A variable key must be an identity or set of identities")
    }
    fun input(role: String, expected: TypeUse): Owner {
        val binding = bindings.bind((catalog.resolve(expected) as Resolution.Ready).value)
        val value = requireNotNull(inputs[role]) { "Missing variable key $role" }
        return key(binding.fromValueAny(value, environment))
    }
    val native = bindings.bind(resolved).nativeClass
    val keys = when {
        native == Protagonist::class -> mapOf("protagonist" to input("protagonist", type))
        native != null && (Identity::class.java.isAssignableFrom(native.java) || native == Set::class) -> {
            val name = requireNotNull(native.simpleName).replaceFirstChar { it.lowercase() }
            mapOf(name to input(name, type))
        }
        else -> resolved.schema.fields.associate { it.key to input(it.key, it.type) }.also {
            require(it.isNotEmpty()) { "Invalid variable key type" }
        }
    }
    return Place(declaration, keys, ValuePath.root)
}

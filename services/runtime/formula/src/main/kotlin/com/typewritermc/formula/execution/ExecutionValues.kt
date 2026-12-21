package com.typewritermc.formula.execution

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.root
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.CheckedChanges
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.eval.VariableBinding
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
) : ValueSource, ValueReads {
    private val graph = TrackedGraph<ValueSource>(this)

    override fun values(reads: QueryReads<ValueSource>) = this
    override fun writable(resource: ResourceId) = resource in variables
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
            val place = variablePlace(id, at.path, requireNotNull(operation.protagonist))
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

fun variablePlace(id: com.typewritermc.types.ResourceId, path: ValuePath, protagonist: com.typewritermc.identity.Protagonist) =
    Place(Declaration.Content(id, path), mapOf("protagonist" to Owner.One(protagonist)), ValuePath.root)

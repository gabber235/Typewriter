package com.typewritermc.engine.events

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.complete
import com.typewritermc.discovery.ChainDeclarations
import com.typewritermc.engine.runtime.CompiledResourceGraph
import com.typewritermc.formula.books.CopiedLink
import com.typewritermc.formula.chain.AvailableOutputs
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.chain.PublishedOutputs
import com.typewritermc.formula.chain.chained
import com.typewritermc.formula.chain.identity
import com.typewritermc.formula.chain.ownField
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.OutletDefinition
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingException
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.named
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValuePath
import skirout.editor.v1.typed_value.PortableValue
import java.util.concurrent.ConcurrentHashMap

/**
 * How chains pass the entries of one publication: what one carries on arrival at each, worked out as the realm works it
 * out for a draft, and whether an entry gives what the links it goes on through declare.
 */
class PublishedChains(
    graph: CompiledResourceGraph,
    declarations: ChainDeclarations,
    private val catalog: CheckedCatalog,
    private val bindings: NativeBindingRegistry,
) {
    /** What chains carry through this publication. */
    val available =
        PublishedOutputs(graph.types.mapKeys { (resource, _) -> resource.chained }, {
            graph.values.records[it.resource.toSkir()]
                ?.fields
                .orEmpty()
        }, graph.edges, declarations, catalog)
    private val running = graph.resources.keys.mapTo(hashSetOf()) { it.identity }
    private val links = graph.links.groupBy { it.holder.identity }
    private val outputs = ConcurrentHashMap<Pair<ResourceIdentity<*>, String>, Set<DeclaredOutput>>()
    private val native = ConcurrentHashMap<TypeUse, NativeBinding<Any?>>()

    /** What the conditions and action inputs of [entry] can read, or null when no chain gets there. */
    fun at(entry: ResourceIdentity<*>): AvailableOutputs? = available.at(entry)

    /** What every link into [entry] fills in. */
    fun inputs(entry: ResourceIdentity<*>): Set<DeclaredOutput> = available.inputs(entry)

    /** Fails when [given] is not what the links in [field] of [entry] declare. */
    fun requireGiven(
        entry: ResourceIdentity<*>,
        field: String?,
        given: Map<String, Any>,
    ) = failOn(entry, problem(field?.let { outputsOf(entry, it) }.orEmpty(), given - available.keptNames(entry)))

    /** Fails when [entry] is of a type that says nothing of beginning a chain, since the entries after it then count on more. */
    fun requireBeginning(entry: ResourceIdentity<*>) {
        val definition = definitionOf(entry) ?: return
        val problem = "begins a chain, which its type has to register with begins"
        failOn(entry, problem.takeUnless { available.declared.begins(definition) })
    }

    /** The copy that the link at [at] in [entry] leads to, or null when this publication has no such link. */
    internal fun lead(
        entry: ResourceIdentity<*>,
        at: ValuePath,
    ): CopiedLink? = links[entry]?.firstOrNull { it.at == at }

    /**
     * What the use of a book hangs behind [at], when that is an outlet in the copy it makes, or null for anything else. The
     * use stores these links and stands in the book around it.
     */
    internal fun behindOutlet(at: ResourceIdentity<*>): List<CopiedLink>? =
        if (available
                .typeOf(at)
                ?.use
                ?.named
                ?.definition == OutletDefinition.id && at in running
        ) {
            links[at].orEmpty()
        } else {
            null
        }

    /**
     * Fails when [entry] has none of [ways] in the field that way is stored in. What an entry can read follows from its
     * published links, so arriving over any other could miss what a formula there always has. A target this publication
     * does not hold is started by nothing, so it is no problem.
     */
    internal fun requireLinked(
        entry: ResourceIdentity<*>,
        ways: Collection<Way>,
    ) = ways.filter { it.to in running }.forEach { way ->
        val problem = "goes on to ${way.to.resource.value}, which none of its published links lead to"
        failOn(entry, problem.takeUnless { links[entry].orEmpty().any { it.to.identity == way.to && it.at?.ownField == way.field } })
    }

    /** Those of [given] the links in [field] of [entry] declare. */
    fun passedOn(
        entry: ResourceIdentity<*>,
        field: String,
        given: Map<String, Any>,
    ): Map<String, Any> {
        val names = outputsOf(entry, field).mapTo(hashSetOf()) { it.name }
        return given.filterKeys { it in names }
    }

    /**
     * [value], which [entry] gave as [name] or which a link filled in for that input of it, as another engine can read it.
     * With [kept] it is of that type, which the changes of the entry decide.
     */
    fun portable(
        entry: ResourceIdentity<*>,
        name: String,
        value: Any,
        kept: TypeUse? = null,
    ): PortableValue {
        if (kept != null) return PortableValue(actualType = kept, payload = nativeOf(kept).encode(value))
        val given = available.typeOf(entry)?.let { available.declared.outputs(it) }.orEmpty() + inputs(entry)
        val declared = given.firstOrNull { it.key == name && it.takes(value) }
        checkNotNull(declared) { "The entry ${entry.resource.value} declares no $name of this type." }
        return PortableValue(actualType = declared.type, payload = nativeOf(declared.type).encode(value))
    }

    /** The value another engine made [portable]. One that is not a whole value of its type throws. */
    fun native(value: PortableValue): Any {
        val complete = resolved(value.actualType).complete(value.payload) as? CompletenessResult.Complete
        requireNotNull(complete) { "A value of a chain is not a complete one." }
        return requireNotNull(nativeOf(value.actualType).decode(complete.value)) { "A value of a chain is empty." }
    }

    private fun failOn(
        entry: ResourceIdentity<*>,
        problem: String?,
    ) = check(problem == null) { "The entry ${entry.resource.value} $problem." }

    private fun definitionOf(entry: ResourceIdentity<*>): TypeDefinitionId? =
        available
            .typeOf(entry)
            ?.use
            ?.named
            ?.definition

    private fun outputsOf(
        entry: ResourceIdentity<*>,
        field: String,
    ): Set<DeclaredOutput> =
        outputs.getOrPut(entry to field) {
            available.typeOf(entry)?.let { available.declared.outputs(it, field) }.orEmpty()
        }

    private fun problem(
        expected: Set<DeclaredOutput>,
        given: Map<String, Any>,
    ): String? {
        expected.firstOrNull { it.name !in given && !it.mayBeNull }?.let { return "does not give ${it.name}, which its links always give" }
        val known = expected.associateBy { it.name }
        given.forEach { (name, value) ->
            val output = known[name] ?: return "gives $name, which its links do not declare"
            if (!output.takes(value)) return "gives ${output.name} a value that is not of its declared type"
        }
        return null
    }

    private fun DeclaredOutput.takes(value: Any): Boolean {
        val binding = nativeOf(type)
        binding.nativeClass?.let { return it.isInstance(value) }
        // Values without a class of their own, such as numbers, text and lists, are told apart by storing them.
        return try {
            val stored = (resolved(type).complete(binding.encode(value)) as? CompletenessResult.Complete)?.value
            stored != null && (type !is TypeUse.ScalarWrapper || binding.decode(stored)?.let { it::class == value::class } == true)
        } catch (_: ClassCastException) {
            return false
        } catch (_: NativeBindingException) {
            return false
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun nativeOf(type: TypeUse): NativeBinding<Any?> =
        native.getOrPut(type) { bindings.bind(resolved(type)) as NativeBinding<Any?> }

    private fun resolved(type: TypeUse): CheckedType =
        when (val resolved = catalog.resolve(type)) {
            is Resolution.Ready -> resolved.value
            is Resolution.Invalid -> error("The type of an output does not resolve: ${resolved.diagnostics}.")
        }
}

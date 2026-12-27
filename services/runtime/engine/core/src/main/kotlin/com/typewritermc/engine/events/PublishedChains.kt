package com.typewritermc.engine.events

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.complete
import com.typewritermc.discovery.ChainDeclarations
import com.typewritermc.engine.runtime.CompiledResourceGraph
import com.typewritermc.events.Supplied
import com.typewritermc.formula.chain.AvailableOutputs
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.chain.LinkOutputs
import com.typewritermc.formula.chain.PublishedOutputs
import com.typewritermc.formula.chain.identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingException
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.named
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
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
    private val types = graph.types.mapKeys { (key, _) -> key.identity }

    /** What chains carry through this publication. */
    val available = PublishedOutputs(types, graph.edges, declarations, catalog)
    private val fields = available.links.groupBy({ it.source to it.target }, { it.field })
    private val outputs = ConcurrentHashMap<Pair<ResourceIdentity<*>, String>, LinkOutputs>()
    private val native = ConcurrentHashMap<TypeUse, NativeBinding<Any?>>()

    /** What the conditions and action inputs of [entry] can read, or null when no chain gets there. */
    fun at(entry: ResourceIdentity<*>): AvailableOutputs? = available.at(entry)

    /** Fails when [given] is not what the links in [field] of [entry] declare. */
    fun requireGiven(
        entry: ResourceIdentity<*>,
        field: String,
        given: Collection<Supplied<*>>,
    ) = failOn(entry, problem(outputsOf(entry, field), given))

    /** Fails when [entry] is of a type that says nothing of beginning a chain, since the entries after it then count on more. */
    fun requireBeginning(entry: ResourceIdentity<*>) {
        val definition = definitionOf(entry) ?: return
        val problem = "begins a chain, which its type has to register with begins"
        failOn(entry, problem.takeUnless { available.declared.begins(definition) })
    }

    /**
     * Fails when [entry] stores no link that chains follow to one of [targets]. What an entry can read follows from its
     * published links, so arriving over any other could miss what a formula there always has. A target this publication
     * does not hold is started by nothing, so it is no problem.
     */
    fun requireLinked(
        entry: ResourceIdentity<*>,
        targets: Collection<ResourceIdentity<*>>,
    ) = targets.filter { it in types }.forEach { target ->
        val problem = "goes on to ${target.resource.value}, which none of its published links lead to"
        failOn(entry, problem.takeUnless { (entry to target) in fields })
    }

    /**
     * Fails when [given] is not what the links from [entry] to each of [targets] declare, or when it has no such link. An
     * entry can link to one target from several fields, and then what one of them declares is enough.
     */
    fun requireGiven(
        entry: ResourceIdentity<*>,
        targets: Collection<ResourceIdentity<*>>,
        given: Collection<Supplied<*>>,
    ) {
        requireLinked(entry, targets)
        targets.distinct().forEach { target ->
            // Without a field only the target stores the link, which then declares nothing.
            val linking = fields[entry to target].orEmpty().distinct()
            val problems = linking.map { field -> problem(field?.let { outputsOf(entry, it) } ?: LinkOutputs.NONE, given) }
            if (problems.isNotEmpty() && problems.none { it == null }) failOn(entry, problems.first())
        }
    }

    /** Those of [given] the links in [field] of [entry] declare. */
    fun passedOn(
        entry: ResourceIdentity<*>,
        field: String,
        given: Collection<Supplied<*>>,
    ): List<Supplied<*>> {
        val names = outputsOf(entry, field).let { it.guaranteed + it.optional }.mapTo(hashSetOf()) { it.name }
        return given.filter { it.output.name in names }
    }

    private fun failOn(
        entry: ResourceIdentity<*>,
        problem: String?,
    ) = check(problem == null) { "The entry ${entry.resource.value} $problem." }

    private fun definitionOf(entry: ResourceIdentity<*>): TypeDefinitionId? = types[entry]?.use?.named?.definition

    private fun outputsOf(
        entry: ResourceIdentity<*>,
        field: String,
    ): LinkOutputs = outputs.getOrPut(entry to field) { types[entry]?.let { available.declared.outputs(it, field) } ?: LinkOutputs.NONE }

    private fun problem(
        expected: LinkOutputs,
        given: Collection<Supplied<*>>,
    ): String? {
        val names = given.mapTo(hashSetOf()) { it.output.name }
        expected.guaranteed.firstOrNull { it.name !in names }?.let { return "does not give ${it.name}, which its links always give" }
        val known = (expected.guaranteed + expected.optional).associateBy { it.name }
        given.forEach { supplied ->
            val output = known[supplied.output.name] ?: return "gives ${supplied.output.name}, which its links do not declare"
            if (!output.takes(supplied.value)) return "gives ${output.name} a value that is not of its declared type"
        }
        return null
    }

    private fun DeclaredOutput.takes(value: Any): Boolean {
        val binding = native.getOrPut(type) { bindingOf(type) }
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
    private fun bindingOf(type: TypeUse): NativeBinding<Any?> = bindings.bind(resolved(type)) as NativeBinding<Any?>

    private fun resolved(type: TypeUse): CheckedType =
        when (val resolved = catalog.resolve(type)) {
            is Resolution.Ready -> resolved.value
            is Resolution.Invalid -> error("The type of an output does not resolve: ${resolved.diagnostics}.")
        }
}

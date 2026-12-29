package com.typewritermc.discovery

import com.typewritermc.authoring.DraftBinding
import com.typewritermc.authoring.FieldPath
import com.typewritermc.checking.DraftType
import com.typewritermc.formula.BindBuilder
import com.typewritermc.formula.BindParameter
import com.typewritermc.formula.DynamicBuilder
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.OutputsBuilder
import com.typewritermc.identity.Engine
import com.typewritermc.stored.Reported
import com.typewritermc.stored.ReportedChoices
import com.typewritermc.types.catalog.BindKey
import com.typewritermc.types.toTemplate
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.RuleOrigin
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.reflect.KClass
import kotlin.reflect.KProperty1

/**
 * One registered hook. It matches like any check subject, so a hook on a parent contract runs for its subtypes in
 * other artifacts, and a hook by definition id runs for every type argument of that definition.
 */
class DynamicHook internal constructor(
    val origin: RuleOrigin,
    val match: ResourceMatch,
    private val dynamic: DynamicBuilder.(DraftBinding) -> Unit,
) {
    /** Runs this hook on the resource [binding] binds; a caller binds through [match] first. */
    fun run(
        builder: DynamicBuilder,
        binding: DraftBinding,
    ) = builder.dynamic(binding)
}

/** One registered bind: what the parameter [key] names is for each resource of exactly its type. */
class BindHook internal constructor(
    val origin: RuleOrigin,
    val key: BindKey,
    /** Whether [key] names a type beside the parameters of its owner. */
    internal val isBeside: Boolean,
    private val bind: BindBuilder.(DraftBinding) -> Unit,
) {
    /** Runs this bind on [binding], the root of a resource of [BindKey.owner] bound to the type its creator's choices give. */
    fun run(
        builder: BindBuilder,
        binding: DraftBinding,
    ) = builder.bind(binding)
}

/** A dynamic provider whose registration failed under [code], or one registration it made that load rejected. */
data class DynamicRegistrationFailure(
    val provider: OwnedDynamic,
    val code: String,
    val cause: Throwable,
)

/**
 * What every dynamic provider registered when the extension loaded: its hooks, its binds, what it said about chains,
 * about what servers report and about the values formulas write out, and the failures load found among them, each of
 * which dropped a provider or one of its registrations unless its code says it stays. The realm and every engine hold the same collection for one catalog generation.
 */
class CollectedDynamics internal constructor(
    val hooks: List<DynamicHook>,
    val binds: List<BindHook>,
    val chains: ChainDeclarations,
    val reported: ReportedKeys,
    val literals: LiteralNames,
    val failures: List<DynamicRegistrationFailure>,
) {
    /** The type parameters some bind computes. */
    internal val bound: Set<BindKey> get() = binds.mapTo(linkedSetOf()) { it.key }

    companion object {
        val NONE =
            CollectedDynamics(
                emptyList(),
                emptyList(),
                ChainDeclarations.NONE,
                ReportedKeys.NONE,
                LiteralNames.NONE,
                emptyList(),
            )
    }
}

/**
 * Runs the registration of every provider in [dynamics]. A bind must name a parameter of a type its own artifact
 * declares among [declarations], or a type beside those; load drops any other bind. A bind matches exactly the type its parameter belongs to.
 * Two binds of one parameter are reported against each provider as duplicate_bind and both stay, so the parameter stays
 * computed and each resource of the type shows the conflict. Load also drops what a provider says about chains of a type
 * another artifact declares, an output whose name the same links already give, and what [ReportedCollection] and
 * [LiteralCollection] refuse.
 */
internal fun collectDynamics(
    dynamics: List<OwnedDynamic>,
    declarations: List<OwnedTypeDeclaration>,
): CollectedDynamics {
    val declared = declarations.groupBy { it.definition.id }
    val hooks = mutableListOf<DynamicHook>()
    val binds = mutableListOf<Pair<OwnedDynamic, BindHook>>()
    val chains = ChainCollection(declared)
    val reported = ReportedCollection(declarations)
    val literals = LiteralCollection(declarations)
    val failures = mutableListOf<DynamicRegistrationFailure>()
    dynamics.forEach { owned ->
        val collector = DynamicCollector(owned, declared)
        runExtension({
            owned.provider.run { collector.register() }
            hooks += collector.hooks
            collector.binds.forEach { bind ->
                when (val rejection = bind.rejection(owned, declared)) {
                    null -> binds += owned to bind
                    else -> failures += rejection
                }
            }
            chains.add(owned, collector.chains)
            reported.add(owned, collector.reported)
            literals.add(owned, collector.literals)
        }) { failure -> failures += DynamicRegistrationFailure(owned, "dynamic_registration_failed", failure) }
    }
    binds.groupBy { (_, bind) -> bind.key }.values.filter { it.size > 1 }.forEach { duplicates ->
        duplicates.forEach { (owned, bind) ->
            val message = "${duplicates.size} binds compute ${bind.key.owner}'s parameter ${bind.key.name}, so none decides it."
            failures += DynamicRegistrationFailure(owned, "duplicate_bind", IllegalStateException(message))
        }
    }
    val collected = chains.collect(failures)
    return CollectedDynamics(
        hooks,
        binds.map { (_, bind) -> bind },
        collected,
        reported.collect(failures),
        literals.collect(failures),
        failures,
    )
}

/** [declaration] with every parameter some bind in [bound] computes marked derived. */
internal fun OwnedTypeDeclaration.withBinds(bound: Set<BindKey>): OwnedTypeDeclaration {
    val definition = definition
    if (definition.parameters.none { BindKey(definition.id, it.name) in bound }) return this
    return copy(definition = definition.withBinds(bound))
}

private fun TypeDefinition.withBinds(bound: Set<BindKey>): TypeDefinition =
    copy(parameters = parameters.map { if (BindKey(id, it.name) in bound) it.copy(derived = true) else it })

/** The failure load drops this bind of [owned] for, or null when it may compute its parameter. */
private fun BindHook.rejection(
    owned: OwnedDynamic,
    declared: Map<TypeDefinitionId, List<OwnedTypeDeclaration>>,
): DynamicRegistrationFailure? {
    val owners = declared[key.owner].orEmpty()
    val isParameter = owners.any { declaration -> declaration.definition.parameters.any { it.name == key.name } }
    val (code, message) =
        when {
            isBeside && isParameter -> {
                "bind_beside_parameter" to "${key.name} is a type parameter of ${key.owner}, so no other type can be called that."
            }

            !isBeside && !isParameter -> {
                "bind_unknown_parameter" to "No declared type ${key.owner} has a type parameter ${key.name}."
            }

            owners.none { it.origin.artifact == owned.origin.artifact } -> {
                "bind_foreign_type" to "Only the artifact that declares ${key.owner} may bind its parameter ${key.name}."
            }

            else -> {
                return null
            }
        }
    return DynamicRegistrationFailure(owned, code, IllegalArgumentException(message))
}

private class DynamicCollector(
    private val owned: OwnedDynamic,
    private val declared: Map<TypeDefinitionId, List<OwnedTypeDeclaration>>,
) : Dynamics {
    val hooks = mutableListOf<DynamicHook>()
    val binds = mutableListOf<BindHook>()
    private val relations = linkedSetOf<RelationId>()
    private val beginnings = linkedSetOf<TypeDefinitionId>()
    private val links = mutableListOf<LinkDeclaration>()

    private val afterChanges = linkedSetOf<LinkField>()
    private val inputs = linkedSetOf<LinkField>()
    private val needs = linkedSetOf<InputDeclaration>()
    private val keep = linkedSetOf<KeepDeclaration>()
    val reported = ReportedRegistrations()
    val literals = mutableListOf<LiteralRegistration>()

    val chains: ChainDeclarations get() = ChainDeclarations(relations, beginnings, links, afterChanges, inputs, needs, keep)

    override fun <D> each(
        type: DraftType<D>,
        dynamic: DynamicBuilder.(D) -> Unit,
    ) {
        hooks += DynamicHook(owned.ruleOrigin, type.match) { binding -> dynamic(type.bind(binding)) }
    }

    override fun each(
        definition: TypeDefinitionId,
        dynamic: DynamicBuilder.(ResourceId) -> Unit,
    ) {
        hooks +=
            DynamicHook(owned.ruleOrigin, ResourceMatch.DefinitionWrapper(definition)) { binding -> dynamic(binding.location.resource) }
    }

    override fun <D> bind(
        parameter: BindParameter<D>,
        bind: BindBuilder.(D) -> Unit,
    ) {
        val key = parameter.key
        binds += BindHook(owned.ruleOrigin, key, parameter.isBeside) { binding -> bind(parameter.draft.bind(binding)) }
    }

    override fun chains(relation: RelationId) {
        relations += relation
    }

    override fun begins(definition: TypeDefinitionId) {
        beginnings += definition
    }

    override fun produces(
        links: FieldPath,
        outputs: OutputsBuilder.() -> Unit,
    ) {
        val said = OutputCollector(links.owner).apply(outputs)
        this.links += LinkDeclaration(links.owner, links.ownField(), said.outputs, said.records)
    }

    override fun afterChanges(links: FieldPath) {
        afterChanges += LinkField(links.owner, links.ownField())
    }

    override fun keeps(
        changes: FieldPath,
        except: FieldPath,
    ) {
        keep += KeepDeclaration(changes.owner, changes.ownField(), except.ownField())
    }

    override fun takes(inputs: FieldPath) {
        this.inputs += LinkField(inputs.owner, inputs.ownField())
    }

    override fun takes(
        definition: TypeDefinitionId,
        name: String,
        type: TypeUse,
    ) {
        needs += InputDeclaration(definition, name, type)
    }

    override fun reported(reported: Reported<*, *, *>) {
        this.reported.keys += reported
    }

    override fun choices(choices: ReportedChoices<*, *, *>) {
        reported.choices += choices
    }

    override fun <V : Any, K : Any, F : Any> fits(
        type: KClass<V>,
        reported: Reported<K, *, F>,
        key: (V) -> K,
        field: KProperty1<V, *>?,
        problem: (V, F) -> String?,
    ) {
        this.reported.limits += LimitRegistration.of(type, reported, key, field, problem)
    }

    override fun <V : Any, K : Any, F : Any> warns(
        type: KClass<V>,
        reported: Reported<K, *, F>,
        key: (V) -> K,
        field: KProperty1<V, *>?,
        problem: (V, F) -> String?,
    ) {
        this.reported.limits += LimitRegistration.of(type, reported, key, field, problem).warning()
    }

    override fun <V : Any, F : Any> fitsServer(
        type: KClass<V>,
        reported: Reported<Engine, *, F>,
        field: KProperty1<V, *>?,
        problem: (V, F) -> String?,
    ) {
        this.reported.limits += LimitRegistration.ofServer(type, reported, field, problem)
    }

    override fun <K : Any> literals(
        domain: String,
        name: String,
        type: KClass<K>,
        read: (String) -> K,
    ) {
        literals += LiteralRegistration(domain, name, type, read)
    }

    private fun FieldPath.ownField(): String {
        val field = path.segments.singleOrNull() as? PathSegment.FieldWrapper
        return requireNotNull(field) { "Links, inputs and changes sit in one of the resource's own fields, and $path is none." }.value.name
    }

    private inner class OutputCollector(
        private val owner: TypeDefinitionId,
    ) : OutputsBuilder {
        val outputs = mutableListOf<OutputDeclaration>()
        val records = mutableListOf<TypeTemplate>()

        override fun field(
            name: String,
            type: TypeUse,
        ) = add(name, type.toTemplate())

        override fun field(
            name: String,
            type: BindParameter<*>,
        ) = add(name, type.template("its output $name"))

        override fun fieldsOf(type: BindParameter<*>) {
            records += type.template("an output for each field of it")
        }

        private fun BindParameter<*>.template(wanted: String): TypeTemplate {
            val parameter =
                this@DynamicCollector
                    .declared[owner]
                    .orEmpty()
                    .takeIf { key.owner == owner }
                    ?.firstNotNullOfOrNull { declaration -> declaration.definition.parameters.firstOrNull { it.name == key.name } }
            requireNotNull(parameter) { "$owner has no type parameter ${key.name}, which $wanted needs." }
            return TypeTemplate.ParameterWrapper(parameter.key)
        }

        private fun add(
            name: String,
            type: TypeTemplate,
        ) {
            require(outputs.none { it.name == name }) { "The output $name is declared twice for one field of $owner." }
            outputs += OutputDeclaration(name, type)
        }
    }
}

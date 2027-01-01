package com.typewritermc.engine.values.testing

import com.typewritermc.authoring.AppliedNativeArguments
import com.typewritermc.authoring.DefaultInitializationRuntime
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.ValueReplacement
import com.typewritermc.authoring.field
import com.typewritermc.authoring.fieldMap
import com.typewritermc.authoring.item
import com.typewritermc.authoring.replace
import com.typewritermc.authoring.root
import com.typewritermc.configurations.Configurations
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.discovery.CatalogAssembly
import com.typewritermc.discovery.CatalogAssemblyContext
import com.typewritermc.discovery.CatalogContributions
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.GeneratedProviderLoader
import com.typewritermc.discovery.GeneratedRulesProvider
import com.typewritermc.discovery.GeneratedTypeProvider
import com.typewritermc.discovery.OwnedConfiguration
import com.typewritermc.discovery.OwnedDynamic
import com.typewritermc.discovery.OwnedNativeBinding
import com.typewritermc.discovery.OwnedTypeDeclaration
import com.typewritermc.discovery.assemble
import com.typewritermc.engine.RESOURCE_GRAPH_FORMAT_REVISION
import com.typewritermc.engine.Root
import com.typewritermc.engine.audiences.AudienceChild
import com.typewritermc.engine.audiences.AudienceEntry
import com.typewritermc.engine.audiences.AudienceTree
import com.typewritermc.engine.events.CancelableEventEntry
import com.typewritermc.engine.events.CancelableEventEntryDefinition
import com.typewritermc.engine.events.CompiledContent
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.EventEntryDefinition
import com.typewritermc.engine.events.PublishedChains
import com.typewritermc.engine.events.Triggerable
import com.typewritermc.engine.pages.Definition
import com.typewritermc.engine.pages.DefinitionDefinition
import com.typewritermc.engine.pages.DefinitionFields
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.pages.SequencePageDefinition
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.VariableDefinition
import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.engine.runtime.AdmittedPublication
import com.typewritermc.engine.runtime.CompiledResourceGraph
import com.typewritermc.engine.runtime.EXECUTION_CATALOG_KINDS
import com.typewritermc.engine.values.EngineFormulas
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.CancelableEventDefinition
import com.typewritermc.events.Event
import com.typewritermc.events.EventContext
import com.typewritermc.events.EventDefinition
import com.typewritermc.events.KEPT_VALUE
import com.typewritermc.events.VARIABLE_ROW
import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.FieldOf
import com.typewritermc.formula.FieldOfDefinition
import com.typewritermc.formula.Fields
import com.typewritermc.formula.Formula
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.FormulaReference
import com.typewritermc.formula.FormulaReferenceDefinition
import com.typewritermc.formula.HeldFieldDefinition
import com.typewritermc.formula.OneValue
import com.typewritermc.formula.OneValueDefinition
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.Var
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.game.GameValue
import com.typewritermc.game.GameValueFields
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.library.Book
import com.typewritermc.library.BookContext
import com.typewritermc.library.BookDefinition
import com.typewritermc.stored.Requirement
import com.typewritermc.testkit.sharedBySuites
import com.typewritermc.types.FORMULA_USE
import com.typewritermc.types.GeneratedNativeField
import com.typewritermc.types.GeneratedRecordNativeBinding
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.DerivedFailure
import com.typewritermc.types.catalog.DerivedTarget
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.contentTypesOf
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.declared
import com.typewritermc.types.functionUse
import com.typewritermc.types.integerScalar
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.qualified
import com.typewritermc.types.record
import com.typewritermc.types.toSkir
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.compiled_content.CompilationContext
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledEdgeOrigin
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.compiled_content.CompiledResource
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.compiled_content.RuntimeCompilationFacts
import skirout.editor.v1.compiled_content.StoredExport
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.NamedTypeTemplate
import skirout.editor.v1.type_catalog.NativeBindingId
import skirout.editor.v1.type_catalog.PublicationId
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.RuleOrigin
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValuePath
import java.nio.file.Path
import kotlin.reflect.KClass

// A publication of real engine entries over the catalog an engine deployment assembles: the core artifact's types,
// bindings and formula functions, engine core's types, and the fixture event. Formulas are checked and run
// against it as an engine runs them.

/** A chat line [protagonist] sent, which a rule may cancel: the chat-like event the formula fixtures' entries are about. */
data class Said(
    val protagonist: Protagonist,
    val message: String,
) : CancelableEvent

/** The catalog declaration of [Said], an event record with a protagonist and a message, as codegen declares one. */
object SaidDefinition : com.typewritermc.authoring.TypeArgument<Said> {
    override val typeUse: TypeUse get() = id.use()
    val id: TypeDefinitionId = TypeDefinitionId.declared("e1f0000000000000000000000000a001")

    val definition: TypeDefinition =
        recordDefinition(
            id,
            "protagonist" to TypeTemplate.createNamed(definition = ProtagonistDefinition.id, arguments = emptyList()),
            "message" to ScalarKind.TEXT.use.toTemplate(),
            parents = listOf(NamedTypeTemplate(definition = CancelableEventDefinition.id, arguments = emptyList())),
        )
}

/** A concrete record type [id] with [fields] in order, each declared on [id] itself, as codegen declares one. */
fun recordDefinition(
    id: TypeDefinitionId,
    vararg fields: Pair<String, TypeTemplate>,
    parents: List<NamedTypeTemplate> = emptyList(),
): TypeDefinition =
    TypeDefinition(
        id = id,
        parameters = emptyList(),
        representation =
            RepresentationTemplate.createRecord(
                fields =
                    fields.map { (name, type) ->
                        FieldDeclaration(
                            owner = FieldOwner(definition = id, name = name),
                            type = type,
                            overrides = emptyList(),
                            fallback = null,
                        )
                    },
                form = RecordForm.CONCRETE,
            ),
        parents = parents,
    )

/** Binds [Said] as codegen binds an event: a named record of its protagonist and message. */
@OptIn(GeneratedSdkApi::class)
object SaidNativeBindingFactory : NativeBindingFactory {
    override val definition: TypeDefinitionId = SaidDefinition.id
    override val provider: NativeBindingId = NativeBindingId(value = "test.said")
    override val nativeClass: KClass<*> = Said::class

    override fun bind(
        actual: CheckedType,
        arguments: AppliedNativeArguments,
    ): NativeBinding<*> =
        GeneratedRecordNativeBinding(
            checked = actual,
            provider = provider,
            signature = "test.said",
            nativeClass = Said::class,
            fields =
                listOf(
                    GeneratedNativeField("protagonist", { arguments.resolver.bind(ProtagonistDefinition.id.use()) }, Said::protagonist),
                    GeneratedNativeField("message", { arguments.resolver.bind(ScalarKind.TEXT.use) }, Said::message),
                ),
            construct = { fields -> Said(fields["protagonist"] as Protagonist, fields["message"] as String) },
        )
}

/** A message for one engine rather than a player, which engines can send each other. */
data class Announced(
    val engine: Engine,
    val message: String,
) : Event

/** The catalog declaration of [Announced], as codegen declares one. */
object AnnouncedDefinition {
    val id: TypeDefinitionId = TypeDefinitionId.declared("e1f0000000000000000000000000a002")

    val definition: TypeDefinition =
        recordDefinition(
            id,
            "engine" to TypeTemplate.createNamed(definition = EngineDefinition.id, arguments = emptyList()),
            "message" to ScalarKind.TEXT.use.toTemplate(),
            parents = listOf(NamedTypeTemplate(definition = EventDefinition.id, arguments = emptyList())),
        )
}

/** Binds [Announced] as codegen binds an event. */
@OptIn(GeneratedSdkApi::class)
object AnnouncedNativeBindingFactory : NativeBindingFactory {
    override val definition: TypeDefinitionId = AnnouncedDefinition.id
    override val provider: NativeBindingId = NativeBindingId(value = "test.announced")
    override val nativeClass: KClass<*> = Announced::class

    override fun bind(
        actual: CheckedType,
        arguments: AppliedNativeArguments,
    ): NativeBinding<*> =
        GeneratedRecordNativeBinding(
            checked = actual,
            provider = provider,
            signature = "test.announced",
            nativeClass = Announced::class,
            fields =
                listOf(
                    GeneratedNativeField("engine", { arguments.resolver.bind(EngineDefinition.id.use()) }, Announced::engine),
                    GeneratedNativeField("message", { arguments.resolver.bind(ScalarKind.TEXT.use) }, Announced::message),
                ),
            construct = { fields -> Announced(fields["engine"] as Engine, fields["message"] as String) },
        )
}

/** The formula types `Int` and `String`, for a Definition's type argument. */
val int: TypeUse = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use
val text: TypeUse = ScalarKind.TEXT.use
val instant: TypeUse = ScalarKind.TIMESTAMP.use

/**
 * One resource of a publication: its id, its actual type, its Kotlin value, and the path inside it a formula naming it
 * reads ([export]), as the realm compiles the resource's exports; none gives a reference. [parts] are stored values the
 * author put in the place of what [value] holds at their paths, such as a formula no Kotlin value could hold there. [typed]
 * are Kotlin values put there the same way, each with the type that Kotlin forgets. [computed] are the types its content
 * decides, which the realm publishes with it.
 */
data class PublishedResource(
    val id: String,
    val type: TypeUse,
    val value: Any,
    val export: ValuePath? = null,
    val parts: Map<ValuePath, DataValue> = emptyMap(),
    val typed: Map<ValuePath, Pair<TypeUse, Any>> = emptyMap(),
    val computed: List<TypeDefinition> = emptyList(),
)

/** A variable of one value of [type], which reads [default] while nothing is stored for its [keys]. */
fun <T> variable(
    id: String,
    type: TypeUse,
    default: T,
    keys: List<Parameter> = emptyList(),
    requirements: List<Requirement<T>> = emptyList(),
): PublishedResource {
    val key = keys.singleOrNull()?.type?.use ?: ScalarKind.UNIT.use
    return PublishedResource(
        id,
        VariableDefinition.id.use(listOf(key, type)),
        Variable<Any, T>(Ref(ResourceId("page")), GraphPlacement(), id, keys, Fields(), requirements),
        export = VariableFields.holds.path,
        typed = mapOf(VariableFields.holds.path to (OneValueDefinition.id.use(listOf(type)) to OneValue(Var.Value(default)))),
        computed = listOf(rowOf(id, keys, KEPT_VALUE to type)),
    )
}

/** The type of a stored row of the variable [id], a record of its [keys] and what is kept for them, as its content gives it. */
private fun rowOf(
    id: String,
    keys: List<Parameter>,
    vararg kept: Pair<String, TypeUse>,
) = recordDefinition(
    TypeDefinitionId.derived(ResourceId(id).toSkir(), VARIABLE_ROW),
    *(keys.map { it.name to it.type.use.toTemplate() } + kept.map { (name, type) -> name to type.toTemplate() }).toTypedArray(),
)

/** A variable whose things for each set of [keys] have [fields], each with the type and the default given for its name. */
fun things(
    id: String,
    keys: List<Parameter>,
    fields: Map<String, Pair<TypeUse, Any?>>,
): PublishedResource {
    val list = VariableFields.holds.path.field(Fields::fields.name)
    val items = fields.keys.map { ListItem(id = ItemId(value = it), value = DataValue.UNFILLED) }

    fun type(name: String) = TypeDefinitionId.derived(ResourceId(id).toSkir(), name)
    return PublishedResource(
        id,
        VariableDefinition.id.use(listOf(type("K").use(), type("T").use())),
        Variable<Any, Any>(Ref(ResourceId("page")), GraphPlacement(), id, keys, Fields()),
        export = VariableFields.holds.path,
        parts =
            mapOf(
                list to DataValue.named(StandardTypes.list.namedUse(listOf(HeldFieldDefinition.id.use())), DataValue.listValue(items)),
            ),
        typed =
            fields.entries.associate { (name, held) ->
                val (type, default) = held
                list.item(ItemId(value = name)) to (FieldOfDefinition.id.use(listOf(type)) to FieldOf(name, Var.Value(default)))
            },
        computed =
            listOf(
                recordDefinition(type("K"), *keys.map { it.name to it.type.use.toTemplate() }.toTypedArray()),
                rowOf(id, emptyList()),
                recordDefinition(type("T"), *fields.map { (name, held) -> name to held.first.toTemplate() }.toTypedArray()),
            ),
    )
}

/** The stored formula [source] in the place of a part of [type], such as one of a Definition's plain value, which reads [context]. */
fun computedPart(
    type: TypeUse,
    source: String,
    context: List<Pair<String, TypeUse>> = emptyList(),
): DataValue =
    DataValue.named(
        VarComputedDefinition.id.namedUse(listOf(type, functionUse(context = context, result = type))),
        DataValue.record(
            "formula" to
                DataValue.named(
                    FORMULA_USE,
                    DataValue.record(
                        "source" to DataValue.StringValueWrapper(source),
                        "references" to
                            DataValue.named(
                                StandardTypes.list.namedUse(listOf(FormulaReferenceDefinition.id.use())),
                                DataValue.listValue(emptyList()),
                            ),
                    ),
                ),
        ),
    )

/**
 * A formula whose [names] each reference the resource of that id, as the realm stores a bound name: at its first
 * occurrence in [source], and at the next one for every time it is named again.
 */
fun formula(
    source: String,
    vararg names: String,
): Formula =
    Formula(
        source,
        names.mapIndexed { index, name ->
            val before = names.take(index).count { it == name }
            val start =
                (0..before).fold(-1) { last, _ ->
                    source.indexOf(name, last + 1).also {
                        require(it >= 0) { "$name does not occur in $source." }
                    }
                }
            FormulaReference(TextSpan(start, start + name.length), Ref<ContentReferences.Source, Resource>(ResourceId(name)))
        },
    )

/**
 * This formula with [name], at its first occurrence, bound to what the entry [producer] gives a chain as [output]. With a
 * [key], [name] is a variable and that output is what it takes this key from.
 */
fun Formula.reading(
    name: String,
    producer: String,
    output: String,
    key: String? = null,
): Formula {
    val start = source.indexOf(name)
    require(start >= 0) { "$name does not occur in $source." }
    val reference =
        FormulaReference(TextSpan(start, start + name.length), Ref<ContentReferences.Source, Resource>(ResourceId(producer)), output, key)
    return copy(references = references + reference)
}

/** A `Definition<T>` named [id] on a static page, holding [value]; [type] is `T`. Naming it reads its value. */
fun definition(
    id: String,
    type: TypeUse,
    value: Var<*, DefinitionScope>,
): PublishedResource =
    PublishedResource(
        id,
        DefinitionDefinition.id.use(listOf(type)),
        @Suppress("UNCHECKED_CAST")
        Definition(Ref(ResourceId("page")), GraphPlacement(), id, value as Var<Any?, DefinitionScope>),
        export = DefinitionFields.value.path,
    )

/**
 * An event entry named [id] about [Said] on the page [page], whose chain starts while [condition] holds and links to
 * [next], or to [refused] when its changes are refused.
 */
fun saidEntry(
    id: String,
    condition: Var<Boolean, EventContext<Said>> = Var.Value(true),
    next: List<String> = emptyList(),
    page: String = "sequence",
    refused: List<String> = emptyList(),
): PublishedResource = eventEntry(id, SaidDefinition.id, condition, next, page, refused)

/**
 * An event entry named [id] about the event type [about] on the page [page], whose chain starts while [condition] holds
 * and links to [next], or to [refused] when its changes are refused.
 */
fun <E : Event> eventEntry(
    id: String,
    about: TypeDefinitionId,
    condition: Var<Boolean, EventContext<E>> = Var.Value(true),
    next: List<String> = emptyList(),
    page: String = "sequence",
    refused: List<String> = emptyList(),
): PublishedResource =
    PublishedResource(
        id,
        EventEntryDefinition.id.use(listOf(about.use())),
        EventEntry(
            page = Ref(ResourceId(page)),
            name = id,
            placement = GraphPlacement(),
            triggers = links(next),
            condition = condition,
            refused = links(refused),
        ),
    )

/** A cancelable event entry [id], called [name], about [Said], which denies it while [cancel] holds and links as [saidEntry] does. */
fun cancelableSaidEntry(
    id: String,
    condition: Var<Boolean, EventContext<Said>> = Var.Value(true),
    cancel: Var<Boolean, EventContext<Said>> = Var.Value(false),
    next: List<String> = emptyList(),
    refused: List<String> = emptyList(),
    name: String = id,
): PublishedResource =
    PublishedResource(
        id,
        CancelableEventEntryDefinition.id.use(listOf(SaidDefinition.id.use())),
        CancelableEventEntry(
            page = Ref(ResourceId("sequence")),
            name = name,
            placement = GraphPlacement(),
            triggers = links(next),
            condition = condition,
            cancel = cancel,
            refused = links(refused),
        ),
    )

/** A book named [id] whose content applies to whom [condition] holds for. */
fun book(
    id: String,
    condition: Var<Boolean, BookContext>,
): PublishedResource =
    PublishedResource(id, BookDefinition.id.use(), Book(library = Ref(ResourceId("library")), title = id, condition = condition))

/** A sequence page named [id] in the book [book]. */
fun sequencePage(
    id: String,
    book: String,
): PublishedResource = PublishedResource(id, SequencePageDefinition.id.use(), SequencePage(book = Ref(ResourceId(book)), name = id))

/** A book named [id] that [condition] guards, with one sequence page named `<id> page` for its entries. */
fun pagedBook(
    id: String,
    condition: Var<Boolean, BookContext>,
): Array<PublishedResource> = arrayOf(book(id, condition), sequencePage("$id page", book = id))

/** The formula functions and code type names of the fixture catalog, as an engine deployment collects them. */
val fixtureFormulas: EngineFormulas by sharedBySuites { FixtureCatalog.CORE.formulas }

/**
 * The catalog a [FormulaPublication] compiles over: the core artifact and engine core as a deployment loads them, the
 * fixture event, and an extension's generated [types] with their [bindings] and formula [functions], such as the entries
 * a test of that extension publishes. Engine core counts as the artifact of [types] and of [dynamics], so the dynamics may
 * say what those types mean.
 */
class FixtureCatalog(
    types: List<GeneratedTypeProvider> = emptyList(),
    bindings: List<NativeBindingFactory> = emptyList(),
    uses: Map<String, com.typewritermc.configurations.ConfigurationSlot> = emptyMap(),
    rules: List<GeneratedRulesProvider> = emptyList(),
    functions: List<FormulaFunction> = emptyList(),
    dynamics: List<DynamicProvider> = emptyList(),
) {
    internal val assembly: CatalogAssembly by sharedBySuites { fixtureAssembly(types, bindings, uses, rules, dynamics) }

    /** The formula functions and code type names of this catalog, as an engine deployment collects them. */
    val formulas: EngineFormulas by sharedBySuites {
        val shared = EngineFormulas.of(assembly)
        EngineFormulas((shared.functions.values.flatten() + functions).groupBy(FormulaFunction::name), shared.typeNames, shared.literals)
    }

    /** The checked types of this catalog, such as to build a presentation over them. */
    val checked: CheckedCatalog get() = assembly.checked

    /** The fields a creator starts from when adding a resource of [selection], before it holds or links to anything. */
    fun startingFields(selection: TypeSelection): Map<String, DataValue> {
        val empty = contentTypesOf({ null }, { _, _ -> DerivedTarget.Missing(DerivedFailure.NoBlock) })
        val checked = assembly.checked.withContent(empty)
        val request =
            ValuePreparationRequest(
                catalog = checked.generation,
                target = PreparationTarget.createResource(id = ResourceId("test:new").toSkir(), configuration = selection),
                suppliedValue = null,
            )
        val prepared = DefaultInitializationRuntime(checked, assembly.bindings.over(checked)).prepareNow(request)
        return (prepared.content as PreparedContent.RecordWrapper).value.fieldMap
    }

    companion object {
        /** The catalog without extensions. */
        val CORE: FixtureCatalog = FixtureCatalog()
    }
}

/**
 * [resources] published together, as an engine admits them: one compiled graph over [catalog]. The links to entries a link
 * may lead to that resources store are published with them, beside [edges].
 */
class FormulaPublication(
    vararg resources: PublishedResource,
    edges: List<CompiledEdge> = emptyList(),
    private val catalog: FixtureCatalog = FixtureCatalog.CORE,
) {
    private val assembly = catalog.assembly.with(resources.flatMap { it.computed })
    val graph: CompiledResourceGraph = assembly.assemble(resources.toList() + resources.toList().configurations(), edges)

    /** This publication as the engine applies it, under the id [publication], its formulas calling what [formulas] gives. */
    fun content(
        formulas: EngineFormulas = catalog.formulas,
        publication: String? = null,
    ): CompiledContent {
        val chains = PublishedChains(graph, assembly.dynamics.chains, assembly.checked, assembly.bindings)
        return CompiledContent(
            graph,
            PublishedValues(
                AdmittedPublication(
                    PublicationId(value = publication ?: "fixture"),
                    graph,
                    assembly.checked,
                    assembly.bindings,
                    emptyList(),
                ),
                formulas,
                assembly.configurationUses,
                chains.available,
            ),
            chains,
            publication,
        )
    }
}

/** The empty section of configurations of a realm that sets none, or nothing when these have one. */
private fun List<PublishedResource>.configurations(): List<PublishedResource> =
    listOf(PublishedResource("configurations", ConfigurationsDefinition.typeUse, Configurations())).filter {
        none { it.value is Configurations }
    }

/** This catalog with the types that published content [computed], as an engine that admits it has. */
private fun CatalogAssembly.with(computed: List<TypeDefinition>): CatalogAssembly {
    if (computed.isEmpty()) return this
    val checked = checked.withContent(contentTypesOf(computed))
    return copy(checked = checked, bindings = bindings.over(checked))
}

private fun CatalogAssembly.assemble(
    resources: List<PublishedResource>,
    edges: List<CompiledEdge>,
): CompiledResourceGraph {
    val compiled = resources.map { it.compiled(this) }
    val steps = resources.filter { it.value is Triggerable }.mapTo(hashSetOf()) { ResourceId(it.id).toSkir() }
    val audiences = resources.filter { it.value is AudienceEntry }.mapTo(hashSetOf()) { ResourceId(it.id).toSkir() }
    val underAudiences = resources.filter { it.value is AudienceChild }.mapTo(hashSetOf()) { ResourceId(it.id).toSkir() }
    val stored =
        compiled.flatMap { it.linksTo(steps, SequenceTriggers.contract.id) } +
            // A setting can name an override too, and is no audience it hangs under.
            compiled.filter { it.key.source in audiences }.flatMap { it.linksTo(underAudiences, AudienceTree.contract.id) }
    val facts =
        RuntimeCompilationFacts(
            formatRevision = RESOURCE_GRAPH_FORMAT_REVISION,
            root = compiled.first().key,
            resources = compiled,
            edges = edges + stored,
            types = resources.flatMap { it.computed },
            relations = emptyList(),
            imports = emptyList(),
        )
    return CompiledResourceGraph.assemble(listOf(facts), relations, checked, bindings)
}

/** Each link of [relation] this record stores to one of [targets], at the place it is stored, as the realm compiles them. */
private fun CompiledResource.linksTo(
    targets: Set<skirout.kernel.v1.resource_id.ResourceId>,
    relation: RelationId,
): List<CompiledEdge> =
    value.payload.linked(ValuePath.root).filter { (_, target) -> target in targets }.map { (at, target) ->
        CompiledEdge(
            source = key,
            target = CompiledResourceKey(source = target, context = key.context),
            origin =
                CompiledEdgeOrigin.createRelation(
                    relation = relation,
                    firstLocation = at,
                    secondLocation = null,
                    inlet = null,
                ),
        )
    }

/** Every resource this value, stored [at] a place, links to. What a formula names is no link a chain follows, so formulas are left out. */
private fun DataValue.linked(at: ValuePath): List<Pair<ValuePath, skirout.kernel.v1.resource_id.ResourceId>> =
    when (this) {
        is DataValue.LinkWrapper -> listOf(at to value.target.resource)
        is DataValue.NamedWrapper -> if (value.actualType.definition == FORMULA_USE.definition) emptyList() else value.payload.linked(at)
        is DataValue.RecordWrapper -> value.fields.flatMap { it.value.linked(at.field(it.name)) }
        is DataValue.ListValueWrapper -> value.items.flatMap { it.value.linked(at.item(it.id)) }
        is DataValue.SetValueWrapper -> value.items.flatMap { it.value.linked(at.item(it.id)) }
        else -> emptyList()
    }

internal fun PublishedResource.compiled(assembly: CatalogAssembly): CompiledResource {
    val checked =
        when (val resolved = assembly.checked.resolve(type)) {
            is Resolution.Ready -> resolved.value
            is Resolution.Invalid -> error("$id has a type that does not resolve: ${resolved.diagnostics}")
        }
    val binding = assembly.bindings.bind(checked)

    @Suppress("UNCHECKED_CAST")
    val native = (binding as NativeBinding<Any>).encode(value)
    val encoded =
        (parts + typed.mapValues { (_, part) -> assembly.encoded(part) }).entries.fold(native) { stored, (path, part) ->
            (stored.replace(path, part) as ValueReplacement.Replaced).value
        } as DataValue.NamedWrapper
    val named = checkNotNull((type as? TypeUse.NamedWrapper)?.value) { "$id needs a named type." }
    return CompiledResource(
        key = CompiledResourceKey(source = ResourceId(id).toSkir(), context = CompilationContext.Root),
        actualType = named,
        bindingProvider = binding.provider,
        bindingSignature = binding.signature,
        value = encoded.value,
        export =
            export?.let {
                when (value) {
                    is Variable<*, *> -> {
                        CompiledExport.StoredWrapper(
                            StoredExport(
                                holds = it,
                                requirements = VariableFields.requirements.path,
                                keys = VariableFields.keys.path,
                                given = false,
                            ),
                        )
                    }

                    is GameValue -> {
                        CompiledExport.StoredWrapper(
                            StoredExport(holds = it, requirements = null, keys = GameValueFields.keys.path, given = true),
                        )
                    }

                    else -> {
                        CompiledExport.ValueWrapper(it)
                    }
                }
            },
    )
}

/** This value as the exact type beside it stores it. */
private fun CatalogAssembly.encoded(part: Pair<TypeUse, Any>): DataValue {
    val type = (checked.resolve(part.first) as Resolution.Ready).value

    @Suppress("UNCHECKED_CAST")
    return (bindings.bind(type) as NativeBinding<Any>).encode(part.second)
}

/**
 * The core artifact and engine core as a deployment loads them, plus the fixture event, and the extension [types] and
 * [bindings] a test adds.
 */
private fun fixtureAssembly(
    types: List<GeneratedTypeProvider>,
    bindings: List<NativeBindingFactory>,
    uses: Map<String, com.typewritermc.configurations.ConfigurationSlot>,
    rules: List<GeneratedRulesProvider>,
    dynamics: List<DynamicProvider>,
): CatalogAssembly {
    val loaded = coreContributions(EXECUTION_CATALOG_KINDS)
    val origin = loaded.declarations.first().origin
    val engineCore = loaded.declarations.first { it.definition.id == EventEntryDefinition.id }.origin
    return loaded
        .copy(
            configurations = loaded.configurations + rules.map { OwnedConfiguration(origin, it.target, it) },
            configurationUses =
                loaded.configurationUses +
                    uses.map { (id, use) ->
                        com.typewritermc.discovery.OwnedConfigurationUse(origin.copy(owner = origin.owner.copy(localIdentity = id)), use)
                    },
            declarations =
                loaded.declarations +
                    OwnedTypeDeclaration(origin, SaidDefinition.definition, nativeClass = Said::class, name = "Said") +
                    OwnedTypeDeclaration(origin, AnnouncedDefinition.definition, nativeClass = Announced::class, name = "Announced") +
                    OwnedTypeDeclaration(engineCore, StepEntryDefinition.definition, nativeClass = StepEntry::class, name = "StepEntry") +
                    types.map { OwnedTypeDeclaration(engineCore, it.definition, it.display, it.nativeClass, it.searchKey, it.name) } +
                    types.flatMap { type -> type.cases.map { OwnedTypeDeclaration(engineCore, it) } },
            nativeBindings =
                loaded.nativeBindings + OwnedNativeBinding(origin, SaidNativeBindingFactory) +
                    OwnedNativeBinding(origin, AnnouncedNativeBindingFactory) +
                    OwnedNativeBinding(engineCore, StepEntryNativeBindingFactory) +
                    bindings.map { OwnedNativeBinding(engineCore, it) },
            dynamics =
                loaded.dynamics +
                    dynamics.mapIndexed { index, provider ->
                        val rule = RuleOrigin(owner = TypeDefinitionId.qualified("test-dynamic", "provider-$index"), ordinal = 0)
                        OwnedDynamic(engineCore, rule, provider)
                    },
        ).assemble(CatalogAssemblyContext(CatalogGeneration(value = "engine formula test")))
}

/** What the core artifact and engine core contribute through their generated providers of [kinds]. */
fun coreContributions(kinds: Set<GeneratedProviderKind>): CatalogContributions =
    GeneratedProviderLoader()
        .load(
            listOf(
                GeneratedProviderArtifact(ArtifactId("typewritermc:core"), Book::class.codeSource()),
                GeneratedProviderArtifact(ArtifactId("typewritermc:engine-core"), Definition::class.codeSource()),
            ),
            DeploymentFacts(),
            DiscoveryDomains.Execution,
            acceptedKinds = kinds,
        ).providers.contributions

private fun KClass<*>.codeSource(): Path =
    Path.of(
        java.protectionDomain.codeSource.location
            .toURI(),
    )

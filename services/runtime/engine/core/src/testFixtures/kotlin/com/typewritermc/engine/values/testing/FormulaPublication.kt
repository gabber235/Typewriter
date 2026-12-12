package com.typewritermc.engine.values.testing

import com.typewritermc.authoring.AppliedNativeArguments
import com.typewritermc.authoring.CompleteValue
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.CatalogAssembly
import com.typewritermc.discovery.CatalogAssemblyContext
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.GeneratedProviderLoader
import com.typewritermc.discovery.GeneratedTypeProvider
import com.typewritermc.discovery.OwnedNativeBinding
import com.typewritermc.discovery.OwnedTypeDeclaration
import com.typewritermc.discovery.assemble
import com.typewritermc.engine.RESOURCE_GRAPH_FORMAT_REVISION
import com.typewritermc.engine.Root
import com.typewritermc.engine.events.CancelableEventEntry
import com.typewritermc.engine.events.CancelableEventEntryDefinition
import com.typewritermc.engine.events.CompiledContent
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.EventEntryDefinition
import com.typewritermc.engine.pages.Definition
import com.typewritermc.engine.pages.DefinitionDefinition
import com.typewritermc.engine.pages.DefinitionFields
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.pages.SequencePageDefinition
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.engine.runtime.CompiledResourceGraph
import com.typewritermc.engine.values.EngineFormulas
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.CancelableEventDefinition
import com.typewritermc.events.EventContext
import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Formula
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.FormulaReference
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.library.Book
import com.typewritermc.library.BookContext
import com.typewritermc.library.BookDefinition
import com.typewritermc.types.EvaluationValues
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.declared
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.integerScalar
import com.typewritermc.types.toSkir
import com.typewritermc.types.toTemplate
import com.typewritermc.types.toValueAny
import com.typewritermc.types.use
import skirout.editor.v1.compiled_content.CompilationContext
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.compiled_content.CompiledResource
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.compiled_content.RuntimeCompilationFacts
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.NamedTypeTemplate
import skirout.editor.v1.type_catalog.NativeBindingId
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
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
object SaidDefinition {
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
                            hasConstructorDefault = false,
                        )
                    },
                form = RecordForm.CONCRETE,
            ),
        parents = parents,
    )

/**
 * Binds [Said] for formulas: a record value with its protagonist and message, each through its own binding. An event
 * reaches a formula as a context value and is never stored, so it has no stored form.
 */
object SaidNativeBindingFactory : NativeBindingFactory {
    override val definition: TypeDefinitionId = SaidDefinition.id
    override val provider: NativeBindingId = NativeBindingId(value = "test.said")
    override val nativeClass: KClass<*> = Said::class

    override fun bind(
        actual: CheckedType,
        arguments: AppliedNativeArguments,
    ): NativeBinding<*> =
        object : NativeBinding<Said> {
            private val protagonist by lazy { arguments.resolver.bind(ProtagonistDefinition.id.use()) }
            override val provider = this@SaidNativeBindingFactory.provider
            override val signature = "test.said"
            override val actualType: TypeUse = actual.use
            override val nativeClass: KClass<*> = Said::class

            override fun encode(value: Said): DataValue = error("An event is never stored.")

            override fun decode(value: CompleteValue): Said = error("An event is never stored.")

            override fun fromValue(
                value: Any?,
                values: EvaluationValues,
            ): Said {
                val record = values.resolve(value) as RecordValue
                return Said(
                    protagonist.fromValueAny(values.resolve(record.fields["protagonist"]), values) as Protagonist,
                    values.resolve(record.fields["message"]) as String,
                )
            }

            override fun toValue(
                value: Said,
                values: EvaluationValues,
            ): Any? =
                RecordValue(
                    actualType,
                    mapOf("protagonist" to protagonist.toValueAny(value.protagonist, values), "message" to value.message),
                )
        }
}

/** The formula types `Int` and `String`, for a Definition's type argument. */
val int: TypeUse = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use
val text: TypeUse = ScalarKind.TEXT.use

/**
 * One resource of a publication: its id, its actual type, its Kotlin value, and the path inside it a formula naming it
 * reads ([export]), as the realm compiles the resource's exports; none gives a reference.
 */
data class PublishedResource(
    val id: String,
    val type: TypeUse,
    val value: Any,
    val export: ValuePath? = null,
)

/**
 * A formula whose [names] each reference the resource of that id, at its first occurrence in [source], as the realm
 * stores a bound name.
 */
fun formula(
    source: String,
    vararg names: String,
): Formula =
    Formula(
        source,
        names.map { name ->
            val start = source.indexOf(name)
            require(start >= 0) { "$name does not occur in $source." }
            FormulaReference(TextSpan(start, start + name.length), Ref<ContentReferences.Source, Resource>(ResourceId(name)))
        },
    )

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

/** Links to the entries [ids], as a triggerable entry stores them. */
fun links(ids: List<String>): Set<Ref<SequenceTriggers.Entry, SequenceEntry>> = ids.mapTo(linkedSetOf()) { Ref(ResourceId(it)) }

/** An event entry named [id] about [Said] on the page [page], whose chain starts while [condition] holds and links to [next]. */
fun saidEntry(
    id: String,
    condition: Var<Boolean, EventContext<Said>> = Var.Value(true),
    page: String = "sequence",
    next: List<String> = emptyList(),
): PublishedResource =
    PublishedResource(
        id,
        EventEntryDefinition.id.use(listOf(SaidDefinition.id.use())),
        EventEntry(page = Ref(ResourceId(page)), name = id, placement = GraphPlacement(), triggers = links(next), condition = condition),
    )

/** A cancelable event entry named [id] about [Said], which denies it while [cancel] holds and links to [next]. */
fun cancelableSaidEntry(
    id: String,
    condition: Var<Boolean, EventContext<Said>> = Var.Value(true),
    cancel: Var<Boolean, EventContext<Said>> = Var.Value(false),
    next: List<String> = emptyList(),
): PublishedResource =
    PublishedResource(
        id,
        CancelableEventEntryDefinition.id.use(listOf(SaidDefinition.id.use())),
        CancelableEventEntry(
            page = Ref(ResourceId("sequence")),
            name = id,
            placement = GraphPlacement(),
            triggers = links(next),
            condition = condition,
            cancel = cancel,
        ),
    )

/** A book named [id] whose content applies to a protagonist while [condition] holds. */
fun book(
    id: String,
    condition: Var<Boolean, BookContext>,
): PublishedResource = PublishedResource(id, BookDefinition.id.use(), Book(library = Ref(ResourceId("library")), condition = condition))

/** A sequence page named [id] in the book [book]. */
fun sequencePage(
    id: String,
    book: String,
): PublishedResource = PublishedResource(id, SequencePageDefinition.id.use(), SequencePage(book = Ref(ResourceId(book)), name = id))

/** The formula functions and code type names of the fixture catalog, as an engine deployment collects them. */
val fixtureFormulas: EngineFormulas by lazy { FixtureCatalog.CORE.formulas }

/**
 * The catalog a [FormulaPublication] compiles over: the core artifact and engine core as a deployment loads them, the
 * fixture event, entries and records, and an extension's generated [types] with their [bindings], such as the entries
 * a test of that extension publishes.
 */
class FixtureCatalog(
    types: List<GeneratedTypeProvider> = emptyList(),
    bindings: List<NativeBindingFactory> = emptyList(),
) {
    internal val assembly: CatalogAssembly by lazy { fixtureAssembly(types, bindings) }

    /** The formula functions and code type names of this catalog, as an engine deployment collects them. */
    val formulas: EngineFormulas by lazy { EngineFormulas.of(assembly) }

    companion object {
        /** The catalog without extensions. */
        val CORE: FixtureCatalog = FixtureCatalog()
    }
}

/** [resources] published together, as an engine admits them: one compiled graph over [catalog]. */
class FormulaPublication(
    vararg resources: PublishedResource,
    private val catalog: FixtureCatalog = FixtureCatalog.CORE,
) {
    val graph: CompiledResourceGraph = catalog.assembly.assemble(resources.toList())

    /** This publication as the engine applies it, its formulas calling what [formulas] gives. */
    fun content(formulas: EngineFormulas = catalog.formulas): CompiledContent =
        CompiledContent(
            graph,
            PublishedValues(graph.records, graph.exports, catalog.assembly.checked, catalog.assembly.bindings, formulas, emptyList()),
        )
}

/** The formula functions of [base], less those named in [withdrawn] at the time a formula is checked. */
class WithdrawableFormulas(
    base: EngineFormulas = fixtureFormulas,
) {
    var withdrawn: Set<String> = emptySet()

    val formulas: EngineFormulas =
        EngineFormulas(
            functions =
                object : AbstractMap<String, List<FormulaFunction>>() {
                    override val entries get() = base.functions.filterKeys { it !in withdrawn }.entries
                },
            typeNames = base.typeNames,
        )
}

private fun CatalogAssembly.assemble(resources: List<PublishedResource>): CompiledResourceGraph {
    val compiled = resources.map { it.compiled(this) }
    val facts =
        RuntimeCompilationFacts(
            formatRevision = RESOURCE_GRAPH_FORMAT_REVISION,
            root = compiled.first().key,
            resources = compiled,
            edges = emptyList(),
            types = emptyList(),
            relations = emptyList(),
        )
    return CompiledResourceGraph.assemble(listOf(facts), relations, checked, bindings)
}

private fun PublishedResource.compiled(assembly: CatalogAssembly): CompiledResource {
    val checked =
        when (val resolved = assembly.checked.resolve(type)) {
            is Resolution.Ready -> resolved.value
            is Resolution.Invalid -> error("$id has a type that does not resolve: ${resolved.diagnostics}")
        }
    val binding = assembly.bindings.bind(checked)

    @Suppress("UNCHECKED_CAST")
    val encoded = (binding as NativeBinding<Any>).encode(value) as DataValue.NamedWrapper
    val named = checkNotNull((type as? TypeUse.NamedWrapper)?.value) { "$id needs a named type." }
    return CompiledResource(
        key = CompiledResourceKey(source = ResourceId(id).toSkir(), context = CompilationContext.Root),
        actualType = named,
        bindingProvider = binding.provider,
        bindingSignature = binding.signature,
        value = encoded.value,
        export = export?.let(CompiledExport::ValueWrapper),
    )
}

/**
 * The core artifact and engine core as a deployment loads them, plus the fixture event, entries and records, and the
 * extension [types] and [bindings] a test adds.
 */
private fun fixtureAssembly(
    types: List<GeneratedTypeProvider>,
    bindings: List<NativeBindingFactory>,
): CatalogAssembly {
    val deployment =
        GeneratedProviderLoader().load(
            listOf(
                GeneratedProviderArtifact(ArtifactId("typewritermc:core"), Book::class.codeSource()),
                GeneratedProviderArtifact(ArtifactId("typewritermc:engine-core"), Definition::class.codeSource()),
            ),
            DeploymentFacts(),
            DiscoveryDomains.Execution,
            acceptedKinds =
                setOf(
                    GeneratedProviderKind.Type,
                    GeneratedProviderKind.NativeBinding,
                    GeneratedProviderKind.Relation,
                    GeneratedProviderKind.EndpointBindings,
                    GeneratedProviderKind.Formula,
                ),
        )
    val loaded = deployment.providers.contributions
    val origin = loaded.declarations.first().origin
    return loaded
        .copy(
            declarations =
                loaded.declarations +
                    OwnedTypeDeclaration(origin, SaidDefinition.definition, nativeClass = Said::class, name = "Said") +
                    OwnedTypeDeclaration(origin, TallyEntryDefinition.definition, nativeClass = TallyEntry::class, name = "TallyEntry") +
                    OwnedTypeDeclaration(origin, SpokenDefinition.definition, nativeClass = Spoken::class, name = "Spoken") +
                    OwnedTypeDeclaration(origin, ChoiceDefinition.definition, nativeClass = Choice::class, name = "Choice") +
                    OwnedTypeDeclaration(
                        origin,
                        DialogueEntryDefinition.definition,
                        nativeClass = DialogueEntry::class,
                        name = "DialogueEntry",
                    ) +
                    types.map { OwnedTypeDeclaration(origin, it.definition, it.display, it.nativeClass, it.searchKey, it.name) },
            nativeBindings =
                loaded.nativeBindings + OwnedNativeBinding(origin, SaidNativeBindingFactory) +
                    OwnedNativeBinding(origin, TallyEntryNativeBindingFactory) +
                    OwnedNativeBinding(origin, SpokenNativeBindingFactory) +
                    OwnedNativeBinding(origin, ChoiceNativeBindingFactory) +
                    OwnedNativeBinding(origin, DialogueEntryNativeBindingFactory) +
                    bindings.map { OwnedNativeBinding(origin, it) },
        ).assemble(CatalogAssemblyContext(CatalogGeneration(value = "engine formula test")))
}

private fun KClass<*>.codeSource(): Path =
    Path.of(
        java.protectionDomain.codeSource.location
            .toURI(),
    )

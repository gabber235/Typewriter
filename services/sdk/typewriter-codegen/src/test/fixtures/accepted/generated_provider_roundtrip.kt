@file:JvmName("GeneratedProviderRoundtrip")

package fixture

import build.skir.JsonFlavor
import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.DefaultInitializationRuntime
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.defaultLabel
import com.typewritermc.authoring.field
import com.typewritermc.authoring.fieldMap
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.configuration.initialize
import com.typewritermc.configuration.name
import com.typewritermc.discovery.Authoring
import com.typewritermc.discovery.CatalogAssemblyContext
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.GeneratedProviderLoader
import com.typewritermc.discovery.assemble
import com.typewritermc.expression.eq
import com.typewritermc.expression.literal
import com.typewritermc.expression.orElse
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.presentation.CollectionProjection
import com.typewritermc.presentation.DefaultPresentationRuntime
import com.typewritermc.presentation.PresentationRuntime
import com.typewritermc.presentation.TypewriterCollectionProjection
import com.typewritermc.presentation.collectionProjection
import com.typewritermc.presentation.projectedCollectionSource
import com.typewritermc.types.DeletionPolicy
import com.typewritermc.types.Many
import com.typewritermc.types.One
import com.typewritermc.types.Owning
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.RelationDeletePolicy
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypeDisplay
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.TypewriterTypeImports
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.fields
import com.typewritermc.types.integer
import com.typewritermc.types.integerScalar
import com.typewritermc.types.items
import com.typewritermc.types.member
import com.typewritermc.types.named
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.record
import com.typewritermc.types.template
import com.typewritermc.types.use
import io.kotest.assertions.assertSoftly
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.serialization.SerialName
import kotlinx.serialization.Transient
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.presentation.PresentationNode
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ExpressionBindingId
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValuePath
import java.math.BigInteger
import java.nio.file.Path

/** Names an Example by its title, keeping the type display accent and icon. */
object ExampleNaming : ExampleDisplay {
    override fun ExampleDisplayScope.label() = title.orIfBlank(defaultLabel())
}

@TypewriterDisplay(
    name = "Example",
    description = "Generated provider display fixture",
    icon = "material-symbols:description",
    color = "#123456",
)
@TypewriterType(id = "a0000000000000000000000000000090")
data class Example(
    val title: String = "",
    val selectedTag: ResourceId = ResourceId("fixture.tag"),
    val selectedTags: List<ResourceId> = listOf(ResourceId("fixture.tag")),
    val unstable: String = failingDefault(),
    val details: ExampleRow? = null,
    val rows: List<ExampleRow> = emptyList(),
    val labels: Map<String, ExampleRow> = emptyMap(),
    val children: List<Ref<ExampleChildren.Parent, Example>> = emptyList(),
) : Resource

private fun failingDefault(): String = error("fixture default failure")

/** Examples own nested examples, so the Example type is the member of an ownership relation. */
@ReferenceContract("a00000000000000000000000000000a1")
interface ExampleChildrenContract : Owning {
    @DeletionPolicy(RelationDeletePolicy.CASCADE)
    interface Parent : One<Example>

    interface Child : Many<Example>
}

@TypewriterType(id = "a0000000000000000000000000000097")
data class ExampleRow(
    val title: String,
    val value: String = "",
    val receiverExpression: String = "",
)

/** A sealed type made only of objects, beside an enum, so both kinds of unit cases cross a record field natively. */
@TypewriterType(id = "a0000000000000000000000000000108")
sealed interface TravelMode {
    data object Walk : TravelMode

    data object Fly : TravelMode
}

@TypewriterType(id = "a0000000000000000000000000000109")
enum class TravelPace { SLOW, FAST }

@TypewriterType(id = "a0000000000000000000000000000110")
data class Travel(
    val mode: TravelMode,
    val pace: TravelPace,
)

@TypewriterType(id = "a0000000000000000000000000000098")
sealed interface StoredContract {
    val stored: String

    val computed: String
        get() = stored.uppercase()
}

@TypewriterType(id = "a0000000000000000000000000000099")
data class StoredValue(
    override val stored: String,
) : StoredContract

private var defaultEvaluations = 0
private var constructorEvaluations = 0
fun evaluationCounts(): Pair<Int, Int> = defaultEvaluations to constructorEvaluations
private fun dependentDefault(base: Int): Int { defaultEvaluations += 1; return base * 3 }

@TypewriterType(id = "a0000000000000000000000000000100")
data class DependentDefaults(
    @SerialName("seed") val base: Int = 2,
    val derived: Int = dependentDefault(base),
    val nullable: String? = "fallback",
    val guarded: Int = error("guarded must be supplied"),
) {
    init { constructorEvaluations += 1 }
}

@TypewriterType(id = "a0000000000000000000000000000199")
data class Pending<T>(@SerialName("caption") val title: String, val item: T)

fun pendingValue(): Any = Pending("known", 42)

@TypewriterType(id = "a0000000000000000000000000000101")
data class GenericDefaults<T>(val value: T, val duplicate: T = value)

@JvmInline
@TypewriterType(id = "a0000000000000000000000000000102")
value class DefaultCount(val value: Int)

@TypewriterType(id = "a0000000000000000000000000000103")
data class WrappedDefaults(val count: DefaultCount = DefaultCount(3), val doubled: Int = count.value * 2)

@TypewriterType(id = "a0000000000000000000000000000104")
data class CancelledDefaults(val value: String = throw kotlinx.coroutines.CancellationException("cancel defaults"))

@TypewriterType(id = "a0000000000000000000000000000105")
data class TransientDefaults(@Transient val hidden: Int = 5, val derived: Int = hidden * 2)

@TypewriterDisplay(name = "Prize pool")
@TypewriterType(id = "a0000000000000000000000000000106")
data class Reward(val coins: Int = 0) {
    @TypewriterType(id = "a0000000000000000000000000000107")
    data class Bonus(val coins: Int = 0)
}

@TypewriterCollectionProjection
fun exampleCollectionProjection(): CollectionProjection<Example, ExampleRow, ExampleRowExpressions> =
    collectionProjection<Example, ExampleRow, ExampleRowExpressions>(
        sourceId = "fixture.examples",
        root = ExampleDefinition.id.namedTemplate(),
        rowType = ExampleRowDefinition.id.template(),
        expressions = ExampleRowExpressionsFactory,
    ) {
        content(ExampleRowFields.title, ExampleFields.title)
    }

// Resource is the parent of every resource type, so this standalone artifact states its definition too.
@TypewriterTypeImports(ResourceId::class, Resource::class)
private object FixtureTypeImports

object ExampleAuthoring : Authoring, com.typewritermc.presentation.PresentationReference {
    val wrapper = WrappedDefaultsDefinition.rules {
        count { initialize { DefaultCount(8) } }
    }
    val cancel = CancelledDefaultsDefinition.rules {
        value { initialize { throw kotlinx.coroutines.CancellationException("cancel initializer") } }
    }
    val validation = ExampleDefinition.rules {
        unstable { initialize { failingDefault() } }
        title { nonBlank() }
        details { whenPresent { title { nonBlank() } } }
        rows {
            items { title { rule { value eq value }.error("self equal") } }
            uniqueBy { title }
        }
        labels {
            keys { nonBlank() }
            values { title { nonBlank() } }
        }
    }

    val inspector = ExampleDefinition.presentation(shared = this) {
        val examples =
            exampleCollectionProjection().projectedCollectionSource {
                relation("identity", resource)
            }
        title { textInput() }
        rows {
            listInput {
                showIf({ (expressions.title eq expressions.title).orElse(literal(false)) }) {
                    title { textInput() }
                }
            }
        }
        collectionLookup(examples, selectedTag.input) {
            found { text(literal("found")) }
            missing { text(literal("missing")) }
        }
        collectionGraph(examples) {
            root(selectedTag.input)
            relation("identity")
            node { text(literal("tag")) }
        }
        collectionGraph(examples) {
            roots(selectedTags.input)
            relation("identity")
            node { text(literal("tag")) }
        }
    }
}

private class FixtureParent(
    parent: ClassLoader,
) : ClassLoader(parent) {
    override fun loadClass(
        name: String,
        resolve: Boolean,
    ): Class<*> {
        if (name.startsWith("fixture.")) throw ClassNotFoundException(name)
        if (
            name.startsWith("com.typewritermc.types.ResourceId") &&
            name != ResourceId::class.java.name &&
            !name.startsWith("${ResourceId::class.java.name}\$")
        ) {
            throw ClassNotFoundException(name)
        }
        return super.loadClass(name, resolve)
    }
}

/** Checks one requirement; every requirement runs and reports its own failures under [name]. */
private fun requirement(name: String, block: () -> Unit) = withClue(name) { assertSoftly { block() } }

private fun integer(value: Int) = DataValue.integer(BigInteger.valueOf(value.toLong()))

fun main(args: Array<String>) {
    requirement("type displays default from the declaration and keep an explicit display") {
        StoredContractDefinition.display shouldBe
            TypeDisplay(name = "Stored contract", description = "", icon = TypeDisplay.DEFAULT_ICON, color = TypeDisplay.DEFAULT_COLOR)
        StoredContractDefinition.searchKey shouldBe null
        ExampleDefinition.display shouldBe
            TypeDisplay(
                name = "Example",
                description = "Generated provider display fixture",
                icon = com.typewritermc.types.Icon.Iconify("material-symbols:description"),
                color = com.typewritermc.types.Color(0xFF123456u),
            )
        ExampleDefinition.searchKey shouldBe "example"
    }
    requirement("a computed property is no stored field") {
        StoredContractDefinition.declaration.representation.shouldBeInstanceOf<RepresentationTemplate.RecordWrapper>()
            .value.fields.map { it.owner.name } shouldBe listOf("stored")
        StoredValueDefinition.declaration.representation.shouldBeInstanceOf<RepresentationTemplate.RecordWrapper>()
            .value.fields.map { it.owner.name } shouldBe listOf("stored")
    }
    requirement("row expressions read each row field from the source") {
        val source = com.typewritermc.expression.input<Any?>(ExpressionBindingId(value = "fixture"))
        val rowExpressions = ExampleRowExpressionsFactory.create(source)
        fun field(name: String) = com.typewritermc.expression.input<Any?>(ExpressionBindingId(value = "fixture"), ValuePath.root.field(name)).toNode()
        rowExpressions.title.toNode() shouldBe field("title")
        rowExpressions.value.toNode() shouldBe field("value")
        rowExpressions.receiverExpression.toNode() shouldBe field("receiverExpression")
    }
    val runtime = DefaultPresentationRuntime()
    val artifact = Path.of(args.single())
    GeneratedProviderLoader().load(
        artifacts = listOf(GeneratedProviderArtifact(ArtifactId("fixture:generated-provider"), artifact)),
        facts = DeploymentFacts(),
        domain = DiscoveryDomains.Realm,
        acceptedKinds = setOf(GeneratedProviderKind.Rules),
        parentClassLoader = FixtureParent(requireNotNull(Example::class.java.classLoader)),
    ).use { deployment ->
        val contributions = deployment.providers.contributions
        check(contributions.configurations.any { it.target == ExampleDefinition.id })
        check(contributions.presentations.isEmpty())
    }
    GeneratedProviderLoader()
        .load(
            artifacts = listOf(GeneratedProviderArtifact(ArtifactId("fixture:generated-provider"), artifact)),
            facts = DeploymentFacts(),
            domain = DiscoveryDomains.Realm,
            acceptedKinds =
                setOf(
                    GeneratedProviderKind.Type,
                    GeneratedProviderKind.NativeBinding,
                    GeneratedProviderKind.Relation,
                    GeneratedProviderKind.EndpointBindings,
                    GeneratedProviderKind.Rules,
                    GeneratedProviderKind.Presentation,
                    GeneratedProviderKind.ResourceDisplay,
                ),
            runtimeServices = mapOf(PresentationRuntime::class.java to runtime),
            parentClassLoader = FixtureParent(requireNotNull(Example::class.java.classLoader)),
        ).use { deployment ->
            val contributions = deployment.providers.contributions
            val assembly = contributions.assemble(CatalogAssemblyContext(CatalogGeneration(value = "fixture")))
            requirement("the loaded artifact publishes the display and search key in the editor catalog") {
                contributions.displays.single().provider.target shouldBe ResourceMatch.DefinitionWrapper(ExampleDefinition.id)
                assembly.editorCatalog.resourceDisplays.single().target shouldBe
                    skirout.editor.v1.type_catalog.ResourceMatch.DefinitionWrapper(ExampleDefinition.id)
                assembly.editorCatalog.types.single { it.definition.id == ExampleDefinition.id }.searchKey shouldBe "example"
            }
            requirement("a sealed type made only of objects and an enum read and write natively through a record field") {
                val checked = (assembly.checked.resolve(TravelDefinition.id.use()) as Resolution.Ready).value
                @Suppress("UNCHECKED_CAST")
                val binding = assembly.bindings.bind(checked) as com.typewritermc.types.NativeBinding<Any>
                val stored =
                    DataValue.named(
                        TravelDefinition.use,
                        DataValue.record(
                            "mode" to DataValue.named(TravelModeFlyDefinition.use, DataValue.UNIT),
                            "pace" to DataValue.named(TravelPaceDefinition.use.member("FAST"), DataValue.UNIT),
                        ),
                    )
                val decoded = binding.decode(checked.complete(stored).shouldBeInstanceOf<CompletenessResult.Complete>().value)
                decoded.toString() shouldBe "Travel(mode=Fly, pace=FAST)"
                binding.encode(decoded) shouldBe stored
            }
            requirement("a type publishes its class name as its source name, whatever its display, and a nested class its own name") {
                val names = assembly.editorCatalog.types.associate { it.definition.id to it.name }
                names[RewardDefinition.id] shouldBe "Reward"
                names[RewardBonusDefinition.id] shouldBe "Bonus"
            }
            requirement("configuration rules reach nested, item, key and value paths") {
                contributions.configurations shouldHaveSize 3
                val configuredPaths =
                    assembly.configuration.filter { it.rules.isNotEmpty() }.map { recipe ->
                        recipe.relativePath.segments.joinToString(".") { segment ->
                            when (segment) {
                                is skirout.editor.v1.type_catalog.FieldPatternSegment.FieldWrapper -> segment.name
                                skirout.editor.v1.type_catalog.FieldPatternSegment.ITEMS -> "items"
                                skirout.editor.v1.type_catalog.FieldPatternSegment.KEYS -> "keys"
                                skirout.editor.v1.type_catalog.FieldPatternSegment.VALUES -> "values"
                                else -> error("Unknown field pattern segment.")
                            }
                        }
                    }
                configuredPaths.shouldContainAll("title", "details.title", "rows.items.title", "labels.keys", "labels.values.title")
            }
            val probeLoader =
                contributions.nativeBindings.single { it.factory.definition == DependentDefaultsDefinition.id }
                    .factory.nativeClass!!.java.classLoader
            fun counts(): Pair<*, *> =
                probeLoader.loadClass("fixture.GeneratedProviderRoundtrip").getMethod("evaluationCounts").invoke(null) as Pair<*, *>
            requirement("a partial application with no optional constructor parameters reads only known fields") {
                val selection = TypeSelection.of(PendingDefinition.id)
                val partial = when (val type = assembly.checked.authoredTypeOf(selection)) {
                    is Resolution.Ready -> type.value as ResourceType.Partial
                    is Resolution.Invalid -> error(type.diagnostics.joinToString())
                }
                val instance = probeLoader.loadClass("fixture.GeneratedProviderRoundtrip").getMethod("pendingValue").invoke(null)
                assembly.bindings.encodePartial(partial, instance) shouldBe
                    mapOf("caption" to DataValue.StringValueWrapper("known"), "item" to DataValue.UNFILLED)
            }
            val initializer = DefaultInitializationRuntime(assembly.checked, assembly.bindings)
            fun prepare(type: NamedTypeUse, fields: Map<String, DataValue>) =
                initializer.prepareNow(
                    ValuePreparationRequest(
                        catalog = assembly.checked.generation,
                        target = PreparationTarget.RecordWrapper(TypeSelection.of(type)),
                        suppliedValue = DataValue.record(fields),
                    ),
                )
            fun fieldsOf(content: PreparedContent) = content.shouldBeInstanceOf<PreparedContent.RecordWrapper>().value.fieldMap
            val supplied = mapOf("seed" to integer(7), "nullable" to DataValue.NULL, "guarded" to integer(20))
            requirement("preparing omitted inputs executes neither native defaults nor the record constructor") {
                val draft = prepare(DependentDefaultsDefinition.use, supplied)
                counts() shouldBe (0 to 0)
                draft.findings.shouldBeEmpty()
                fieldsOf(draft.content)["derived"] shouldBe integer(0)
            }
            requirement("explicit unfinished and null inputs are retained") {
                val fields = supplied + ("derived" to DataValue.UNFILLED)
                fieldsOf(prepare(DependentDefaultsDefinition.use, fields).content) shouldBe fields
                counts() shouldBe (0 to 0)
            }
            requirement("initializer errors are reported at their field") {
                val failed = prepare(ExampleDefinition.use, emptyMap())
                failed.findings.single { it.code == "field_initializer_failed" }.relativePath?.segments shouldBe
                    listOf(PathSegment.createField(name = "unstable"))
            }
            requirement("generic and transient constructor expressions are ignored and a wrapped initializer is encoded") {
                fieldsOf(prepare(TransientDefaultsDefinition.use, emptyMap()).content) shouldBe mapOf("derived" to integer(0))
                val intType = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use
                val generic = prepare(GenericDefaultsDefinition.applied(listOf(intType)), mapOf("value" to integer(9)))
                generic.findings.shouldBeEmpty()
                fieldsOf(generic.content)["duplicate"] shouldBe integer(0)
                val wrapped = prepare(WrappedDefaultsDefinition.use, emptyMap())
                wrapped.findings.shouldBeEmpty()
                fieldsOf(wrapped.content)["count"] shouldBe DataValue.named(DefaultCountDefinition.use, integer(8))
                fieldsOf(wrapped.content)["doubled"] shouldBe integer(0)
            }
            requirement("a cancelled initializer cancels preparation") {
                shouldThrow<kotlinx.coroutines.CancellationException> { prepare(CancelledDefaultsDefinition.use, emptyMap()) }
            }
            requirement("generated providers operate under a freshly assembled catalog and resolver") {
                var replacementCountBindings = 0
                val replacementContributions =
                    contributions.copy(
                        nativeBindings =
                            contributions.nativeBindings.map { owned ->
                                if (owned.factory.definition != DefaultCountDefinition.id) {
                                    owned
                                } else {
                                    owned.copy(
                                        factory =
                                            object : com.typewritermc.types.NativeBindingFactory by owned.factory {
                                                override fun bind(
                                                    actual: com.typewritermc.types.catalog.CheckedType,
                                                    arguments: com.typewritermc.authoring.AppliedNativeArguments,
                                                ): com.typewritermc.types.NativeBinding<*> {
                                                    replacementCountBindings += 1
                                                    return owned.factory.bind(actual, arguments)
                                                }
                                            },
                                    )
                                }
                            },
                    )
                val replacement = replacementContributions.assemble(CatalogAssemblyContext(CatalogGeneration(value = "fixture replacement")))
                val replacementInitializer = DefaultInitializationRuntime(replacement.checked, replacement.bindings)
                fun prepareReplacement(type: NamedTypeUse, fields: Map<String, DataValue>) =
                    replacementInitializer.prepareNow(
                        ValuePreparationRequest(
                            catalog = replacement.checked.generation,
                            target = PreparationTarget.RecordWrapper(TypeSelection.of(type)),
                            suppliedValue = DataValue.record(fields),
                        ),
                    )
                replacementCountBindings = 0
                val replacementWrapped =
                    prepareReplacement(WrappedDefaultsDefinition.use, emptyMap())
                replacementWrapped.findings.shouldBeEmpty()
                fieldsOf(replacementWrapped.content)["count"] shouldBe DataValue.named(DefaultCountDefinition.use, integer(8))
                replacementCountBindings shouldBe 1
                val replacementDefaults = prepareReplacement(DependentDefaultsDefinition.use, supplied)
                replacementDefaults.findings.shouldBeEmpty()
                fieldsOf(replacementDefaults.content)["derived"] shouldBe integer(0)
                counts() shouldBe (0 to 0)
            }
            requirement("named_authoring_keeps_distinct_origins") {
                contributions.presentations shouldHaveSize 1
                val view = contributions.presentations.single()
                view.references shouldHaveSize 2
                view.references.all { view.accepts(it) } shouldBe true
                view.accepts(object : com.typewritermc.presentation.PresentationReference {}) shouldBe false
                check(view.origin != contributions.configurations.single { it.target == ExampleDefinition.id }.origin)
                check(view.origin.owner.localIdentity.contains("inspector"))
                check(contributions.configurations.single { it.target == ExampleDefinition.id }.origin.owner.localIdentity.contains("validation"))
            }
            requirement("the inspector draws one collection graph per declared root field") {
                val material = assembly.editorCatalog.presentationMaterials.single()
                material.dependencies.collections.single().relations.single().relationId shouldBe "identity"
                material.layout.collectionGraphRootFields() shouldContainExactlyInAnyOrder listOf("selectedTag", "selectedTags")
            }
        }
}

/**
 * The root field each collection graph anywhere in this layout reads, found in the readable wire form so the check
 * holds whatever containers wrap the graphs.
 */
private fun PresentationNode.collectionGraphRootFields(): List<String> {
    val graphs = mutableListOf<JsonObject>()
    fun visit(element: JsonElement) {
        when (element) {
            is JsonObject -> {
                if (element["kind"]?.jsonPrimitive?.content == "collection_graph") graphs += element.getValue("value").jsonObject
                element.values.forEach(::visit)
            }
            is JsonArray -> element.forEach(::visit)
            else -> Unit
        }
    }
    visit(PresentationNode.serializer.toJson(this, JsonFlavor.READABLE))
    return graphs.map { graph ->
        val names = mutableListOf<String>()
        fun fieldNames(element: JsonElement) {
            when (element) {
                is JsonObject -> {
                    if (element["kind"]?.jsonPrimitive?.content == "field") {
                        names += element.getValue("value").jsonObject.getValue("name").jsonPrimitive.content
                    }
                    element.values.forEach(::fieldNames)
                }
                is JsonArray -> element.forEach(::fieldNames)
                else -> Unit
            }
        }
        fieldNames(graph.getValue("roots"))
        names.single()
    }
}

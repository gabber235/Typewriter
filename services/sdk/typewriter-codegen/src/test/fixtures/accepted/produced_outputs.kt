package fixture

import com.typewritermc.authoring.FieldPath
import com.typewritermc.checking.DraftType
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.discovery.GeneratedProviderLoader
import com.typewritermc.events.Output
import com.typewritermc.formula.BindBuilder
import com.typewritermc.formula.BindParameter
import com.typewritermc.formula.DynamicBuilder
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.OutputsBuilder
import com.typewritermc.formula.Produces
import com.typewritermc.identity.Engine
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.stored.Reported
import com.typewritermc.stored.ReportedChoices
import com.typewritermc.types.Many
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.nullable
import com.typewritermc.types.use
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId
import java.nio.file.Path
import kotlin.reflect.KClass
import kotlin.reflect.KProperty1
import kotlin.reflect.typeOf

@TypewriterType(id = "a0000000000000000000000000000991")
data class Chosen(
    val index: Int,
)

@TypewriterType(id = "a0000000000000000000000000000992")
data class Tip(
    val text: String,
)

@TypewriterType(id = "a0000000000000000000000000000993")
data class Declined(
    val why: String,
)

/** A contract's links produce for every type below it, so the type itself says only what it adds. */
@TypewriterRecordContract
interface Declinable : Resource {
    @Produces(Declined::class)
    val declined: Set<Ref<QuestionLinks.Source, Declinable>>
}

/** A link that stores something beside where it leads. */
@TypewriterType(id = "a0000000000000000000000000000990")
data class Skip(
    val to: Ref<QuestionLinks.Source, Declinable>,
    val silent: Boolean = false,
)

@TypewriterType(id = "a0000000000000000000000000000994")
data class Question(
    @Produces(Chosen::class, optional = [Tip::class])
    val answered: Set<Ref<QuestionLinks.Source, Declinable>> = emptySet(),
    @Produces(Chosen::class)
    val skipped: List<Skip> = emptyList(),
    override val declined: Set<Ref<QuestionLinks.Source, Declinable>> = emptySet(),
) : Declinable

@ReferenceContract("a0000000000000000000000000000995")
interface QuestionLinksContract {
    interface Source : Many<Declinable>

    interface Target : Many<Declinable>
}

/** Records which outputs a provider registers on which links. */
class RecordingOutputs : Dynamics {
    val produced = mutableMapOf<FieldPath, List<Pair<String, TypeUse>>>()

    override fun <D> each(
        type: DraftType<D>,
        dynamic: DynamicBuilder.(D) -> Unit,
    ) = Unit

    override fun each(
        definition: TypeDefinitionId,
        dynamic: DynamicBuilder.(ResourceId) -> Unit,
    ) = Unit

    override fun <D> bind(
        parameter: BindParameter<D>,
        bind: BindBuilder.(D) -> Unit,
    ) = Unit

    override fun chains(relation: RelationId) = Unit

    override fun begins(definition: TypeDefinitionId) = Unit

    override fun produces(
        links: FieldPath,
        outputs: OutputsBuilder.() -> Unit,
    ) {
        val said = mutableListOf<Pair<String, TypeUse>>()
        val builder =
            object : OutputsBuilder {
                override fun field(
                    name: String,
                    type: TypeUse,
                ) {
                    said += name to type
                }

                override fun field(
                    name: String,
                    type: BindParameter<*>,
                ) = error("No output here depends on a type argument.")

                override fun fieldsOf(type: BindParameter<*>) = error("No output here depends on a type argument.")
            }
        builder.outputs()
        produced[links] = said
    }

    override fun afterChanges(links: FieldPath) = Unit

    override fun keeps(
        changes: FieldPath,
        except: FieldPath,
    ) = Unit

    override fun takes(inputs: FieldPath) = Unit

    override fun takes(
        definition: TypeDefinitionId,
        name: String,
        type: TypeUse,
    ) = Unit

    override fun reported(reported: Reported<*, *, *>) = Unit

    override fun choices(choices: ReportedChoices<*, *, *>) = Unit

    override fun <V : Any, K : Any, F : Any> fits(
        type: KClass<V>,
        reported: Reported<K, *, F>,
        key: (V) -> K,
        field: KProperty1<V, *>?,
        problem: (V, F) -> String?,
    ) = Unit

    override fun <V : Any, K : Any, F : Any> warns(
        type: KClass<V>,
        reported: Reported<K, *, F>,
        key: (V) -> K,
        field: KProperty1<V, *>?,
        problem: (V, F) -> String?,
    ) = Unit

    override fun <V : Any, F : Any> fitsServer(
        type: KClass<V>,
        reported: Reported<Engine, *, F>,
        field: KProperty1<V, *>?,
        problem: (V, F) -> String?,
    ) = Unit

    override fun <K : Any> literals(
        domain: String,
        name: String,
        type: KClass<K>,
        read: (String) -> K,
    ) = Unit
}

/** Each output is named after its type, has a typed handle, and is registered on the links that declare it. */
fun main(args: Array<String>) {
    QuestionOutputs.chosen shouldBe Output<Chosen>("chosen", typeOf<Chosen>())
    QuestionOutputs.tip shouldBe Output<Tip>("tip", typeOf<Tip>())
    DeclinableOutputs.declined shouldBe Output<Declined>("declined", typeOf<Declined>())

    GeneratedProviderLoader()
        .load(
            listOf(GeneratedProviderArtifact(ArtifactId("fixture"), Path.of(args.single()))),
            DeploymentFacts(emptyMap()),
            DiscoveryDomains.Realm,
        ).use { deployment ->
            val recording = RecordingOutputs()
            deployment.providers.contributions.dynamics.forEach { it.provider.run { recording.register() } }
            val found = recording.produced.entries.associate { (links, outputs) -> (links.owner to links.path) to outputs }
            found shouldBe
                mapOf(
                    (QuestionDefinition.id to QuestionFields.answered.path) to
                        listOf(
                            "chosen" to ChosenDefinition.id.use(),
                            "tip" to TipDefinition.id.use().nullable(),
                        ),
                    (QuestionDefinition.id to QuestionFields.skipped.path) to
                        listOf("chosen" to ChosenDefinition.id.use()),
                    (DeclinableDefinition.id to DeclinableFields.declined.path) to
                        listOf("declined" to DeclinedDefinition.id.use()),
                )
        }
}

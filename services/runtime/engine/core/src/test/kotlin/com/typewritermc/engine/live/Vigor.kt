package com.typewritermc.engine.live

import com.typewritermc.authoring.AppliedNativeArguments
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.discovery.GeneratedTypeProvider
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.values.EngineFormulas
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.fixtureFormulas
import com.typewritermc.engine.values.testing.recordDefinition
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Event
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.LiveWriter
import com.typewritermc.events.Param
import com.typewritermc.events.RuleInput
import com.typewritermc.events.Source
import com.typewritermc.events.ruleType
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveDefinition
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.live.liveReader
import com.typewritermc.live.present
import com.typewritermc.stored.Added
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Removed
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.testkit.sharedBySuites
import com.typewritermc.types.GeneratedNativeField
import com.typewritermc.types.GeneratedRecordNativeBinding
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.declared
import com.typewritermc.types.floatScalar
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.FloatWidth
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.NamedTypeTemplate
import skirout.editor.v1.type_catalog.NativeBindingId
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.KClass
import kotlin.reflect.typeOf

/** A live number of a protagonist, with the parts KSP generates for a real one. */
data class Vigor(
    val protagonist: Protagonist,
    val value: Double,
) : Live

private const val VIGOR = "e1f0000000000000000000000000b001"

fun vigorKey(protagonist: Protagonist): LiveKey<Vigor> = LiveKey(VIGOR, mapOf("protagonist" to protagonist))

class VigorShape : LiveShape<Vigor> {
    override val type = typeOf<Vigor>()
    override val declaration = VIGOR
    override val inputs = listOf(RuleInput("protagonist", typeOf<Protagonist>()))

    override fun key(value: Vigor) = vigorKey(value.protagonist)
}

/** The catalog declaration of [Vigor], as codegen declares one. */
object VigorDefinition : GeneratedTypeProvider {
    val id: TypeDefinitionId = TypeDefinitionId.declared(VIGOR)

    override val definition: TypeDefinition =
        recordDefinition(
            id,
            "protagonist" to TypeTemplate.createNamed(definition = ProtagonistDefinition.id, arguments = emptyList()),
            "value" to floatScalar(FloatWidth.SIXTY_FOUR).use.toTemplate(),
            parents = listOf(NamedTypeTemplate(definition = LiveDefinition.id, arguments = emptyList())),
        )
    override val nativeClass: KClass<*> = Vigor::class
    override val name: String = "Vigor"
}

/** Binds [Vigor] as codegen binds a live value. */
@OptIn(GeneratedSdkApi::class)
object VigorNativeBindingFactory : NativeBindingFactory {
    override val definition: TypeDefinitionId = VigorDefinition.id
    override val provider: NativeBindingId = NativeBindingId(value = "test.vigor")
    override val nativeClass: KClass<*> = Vigor::class

    override fun bind(
        actual: CheckedType,
        arguments: AppliedNativeArguments,
    ): NativeBinding<*> =
        GeneratedRecordNativeBinding(
            checked = actual,
            provider = provider,
            signature = "test.vigor",
            nativeClass = Vigor::class,
            fields =
                listOf(
                    GeneratedNativeField("protagonist", { arguments.resolver.bind(ProtagonistDefinition.id.use()) }, Vigor::protagonist),
                    GeneratedNativeField("value", { arguments.resolver.bind(floatScalar(FloatWidth.SIXTY_FOUR).use) }, Vigor::value),
                ),
            construct = { fields -> Vigor(fields["protagonist"] as Protagonist, fields["value"] as Double) },
        )
}

/** Records of a deployment that knows [Vigor]. */
val vigorCodec: StoredCodec by sharedBySuites {
    val catalog = FixtureCatalog(listOf(VigorDefinition), listOf(VigorNativeBindingFactory))
    FormulaPublication(saidEntry("start"), catalog = catalog).content().values.run { StoredCodec(this.catalog, bindings) }
}

private val signature =
    FunctionTypeTemplate(
        context =
            listOf(
                FunctionParameterTemplate(
                    name = "protagonist",
                    type = TypeTemplate.createNamed(definition = ProtagonistDefinition.id, arguments = emptyList()),
                ),
            ),
        parameters = emptyList(),
        result = floatScalar(FloatWidth.SIXTY_FOUR).use.toTemplate(),
    )

/** The fixture formulas and `vigor`. */
val vigorFormulas: EngineFormulas by sharedBySuites { vigorFormulas {} }

/** [vigorFormulas], calling [reading] each time a formula reads a vigor. */
fun vigorFormulas(reading: () -> Unit): EngineFormulas {
    val reader =
        liveReader("vigor", signature) { arguments ->
            reading()
            val owner = intoKotlin(arguments.single(), signature.context.single().type) as Protagonist
            fromKotlin(present(vigorKey(owner)).value, signature.result)
        }
    return EngineFormulas(fixtureFormulas.functions + ("vigor" to listOf(reader)), fixtureFormulas.typeNames)
}

/** Time passing, about nobody, as a tick is. */
data object Beat : Event

/** Raises [Beat] when the test says so, and can be asked for one before that unless [mirrors]. */
class Beats(
    private val mirrors: Boolean = false,
) : Source<Beat, Unit> {
    private val source = plainSource(Beat::class)
    override val event = source.event
    override val subscription = source.subscription
    val open: Boolean get() = source.open

    override fun open(sink: com.typewritermc.events.Sink<Beat>) = source.open(sink)

    override fun first(
        subscription: Unit,
        resource: ResourceIdentity<Entry>?,
    ): Beat? = Beat.takeUnless { mirrors }

    fun beat() = source.fire(Beat)
}

/** Writes the vigor each protagonist has in [levels], and none for one without a level. [asked] is who it ran for. */
class VigorWriter(
    vararg levels: Pair<Protagonist, Double>,
) : LiveWriter<Beat> {
    val levels = ConcurrentHashMap(levels.toMap())
    val asked: MutableList<Protagonist> = CopyOnWriteArrayList()

    override val declaration = VIGOR
    override val event = Beat::class
    override val params = listOf(Param.Identity(typeOf<Protagonist>()))

    override fun write(
        event: Beat,
        values: List<Any?>,
    ): Vigor? {
        val protagonist = values.single() as Protagonist
        asked += protagonist
        return levels[protagonist]?.let { Vigor(protagonist, it) }
    }
}

/** Works out that every protagonist has [level] vigor [since] a moment, without any writer. */
class ComputedVigor(
    private val level: Double,
    private val since: Instant,
) : ComputedLive<Vigor> {
    override val declaration = VIGOR

    override fun query(key: LiveKey<Vigor>): Query<EngineState, LiveAnswer<Vigor>> =
        Constant(LiveAnswer.Present(Vigor(key.identities.getValue("protagonist") as Protagonist, level)))

    override fun since(key: LiveKey<Vigor>): Query<EngineState, Instant> = Constant(since)
}

/** Works out where everyone stands, for the keys in [asked]. It takes every key it gets to be complete. */
class ComputedStanding : ComputedLive<Standing> {
    override val declaration = StandingShape().declaration
    val asked: MutableList<LiveKey<Standing>> = CopyOnWriteArrayList()

    @Suppress("UNCHECKED_CAST")
    override fun query(key: LiveKey<Standing>): Query<EngineState, LiveAnswer<Standing>> {
        asked += key
        val place = key.identities.getValue("place") as ResourceIdentity<Entry>
        return Constant(LiveAnswer.Present(Standing(key.identities.getValue("protagonist") as Protagonist, place)))
    }
}

private data class Constant<V>(
    val value: V,
) : Query<EngineState, V> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): V = value
}

/** A hand written writer of [shape]'s live type on [event], as KSP generates one for a rule. */
class WriterOf<E : Event>(
    shape: LiveShape<*>,
    override val event: KClass<E>,
    vararg params: Param,
    override val subscription: HandlerSubscription? = null,
    private val say: (event: E, values: List<Any?>) -> Live?,
) : LiveWriter<E> {
    override val declaration = shape.declaration
    override val params = params.toList()

    override fun write(
        event: E,
        values: List<Any?>,
    ): Live? = say(event, values)
}

/** [protagonist] was hit and has [left] vigor: an event that carries the value, so two in one tick differ. */
data class Struck(
    val protagonist: Protagonist,
    val left: Double,
) : Event

class StruckShape : EventShape<Struck> {
    override val event = Struck::class
    override val subjectType = Protagonist::class
    override val identityTypes = mapOf("protagonist" to Protagonist::class.ruleType())

    override fun subject(event: Struck): Identity = event.protagonist

    override fun identities(event: Struck) = mapOf("protagonist" to event.protagonist)
}

/** That [protagonist] stands in [place]: a live value with two keys. */
data class Standing(
    val protagonist: Protagonist,
    val place: ResourceIdentity<Entry>,
) : Live

class StandingShape : LiveShape<Standing> {
    override val type = typeOf<Standing>()
    override val declaration = "e1f0000000000000000000000000b002"
    override val inputs =
        listOf(RuleInput("protagonist", typeOf<Protagonist>()), RuleInput("place", typeOf<ResourceIdentity<Entry>>()))

    override fun key(value: Standing) = standingKey(value.protagonist, value.place)
}

fun standingKey(
    protagonist: Protagonist,
    place: ResourceIdentity<Entry>,
): LiveKey<Standing> = LiveKey(StandingShape().declaration, mapOf("protagonist" to protagonist, "place" to place))

/** [protagonist] went into [place], or out of it. */
data class Crossed(
    val protagonist: Protagonist,
    val place: ResourceIdentity<Entry>,
    val inside: Boolean,
) : Event

class CrossedShape : EventShape<Crossed> {
    override val event = Crossed::class
    override val identityTypes =
        mapOf("protagonist" to Protagonist::class.ruleType(), "place" to typeOf<ResourceIdentity<Entry>>())

    override fun subject(event: Crossed): Identity = event.protagonist

    override fun identities(event: Crossed) = mapOf("protagonist" to event.protagonist, "place" to event.place)
}

/** Handlers on everything a vigor can do, each told change as one short line in [lines]. */
class VigorTold {
    val lines: MutableList<String> = CopyOnWriteArrayList()

    @Suppress("UNCHECKED_CAST")
    val handlers: Array<AfterHandler<*>> =
        arrayOf(
            on(Added::class as KClass<Added<Vigor>>) { "added ${it.value.value} by ${it.because}" },
            on(Changed::class as KClass<Changed<Vigor>>) { "changed ${it.old.value} to ${it.new.value}" },
            on(Removed::class as KClass<Removed<Vigor>>) { "removed ${it.value.value} by ${it.because}" },
        )

    private fun <E : Event> on(
        event: KClass<E>,
        line: (E) -> String,
    ): AfterHandler<E> =
        object : AfterHandler<E> {
            override val event = event
            override val params = emptyList<Param>()
            override val subscription = HandlerSubscription.Object(StoredSubscription(VIGOR))

            override suspend fun run(
                event: E,
                values: List<Any?>,
            ) {
                lines += line(event)
            }
        }
}

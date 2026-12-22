package com.typewritermc.engine.live

import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.values.EngineFormulas
import com.typewritermc.engine.values.testing.fixtureFormulas
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.Event
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.LiveWriter
import com.typewritermc.events.Param
import com.typewritermc.events.RuleInput
import com.typewritermc.events.Source
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.live.liveReader
import com.typewritermc.live.present
import com.typewritermc.stored.Added
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Removed
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.types.floatScalar
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.FloatWidth
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.TypeTemplate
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
val vigorFormulas: EngineFormulas by lazy {
    val reader =
        liveReader("vigor", signature) { arguments ->
            val owner = intoKotlin(arguments.single(), signature.context.single().type) as Protagonist
            fromKotlin(present(vigorKey(owner)).value, signature.result)
        }
    EngineFormulas(fixtureFormulas.functions + ("vigor" to listOf(reader)), fixtureFormulas.typeNames)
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

    override fun first(subscription: Unit): Beat? = Beat.takeUnless { mirrors }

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

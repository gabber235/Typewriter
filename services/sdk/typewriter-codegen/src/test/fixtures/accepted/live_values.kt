package fixture

import com.typewritermc.events.Event
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.LiveWriter
import com.typewritermc.events.Param
import com.typewritermc.events.Rule
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.Added
import com.typewritermc.stored.Because
import com.typewritermc.stored.Key
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.TypewriterType
import kotlin.coroutines.Continuation
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.coroutines.startCoroutine
import skirout.editor.v1.type_catalog.TypeTemplate
import kotlin.reflect.typeOf

@TypewriterType(id = "a0000000000000000000000000000887")
data class Stamina(@Key val runner: Protagonist, val left: Double) : Live

@TypewriterType(id = "a0000000000000000000000000000888")
data class Stepped(val runner: Protagonist, val left: Double) : Event

@Rule
fun Stepped.stamina(): Stamina? = if (left < 0) null else Stamina(runner, left)

/** How often a [Breath] is raised. */
@TypewriterType(id = "a0000000000000000000000000000894")
object EveryBreath

@TypewriterType(id = "a0000000000000000000000000000895")
data class Breath<S : Any>(override val subscription: S) : SubscribedEvent<S>

@Rule
fun Breath<EveryBreath>.rest(runner: Protagonist, every: EveryBreath): Stamina? = if (every === subscription) Stamina(runner, 1.0) else null

@TypewriterType(id = "a0000000000000000000000000000896")
data class Tired(@Key val runner: Protagonist, val left: Double) : Live

@Rule
fun Stamina.tired(): Tired? = if (left < 5) Tired(runner, left) else null

@TypewriterType(id = "a0000000000000000000000000000897")
data class Company(@Key val runner: Protagonist, @Key val friend: Protagonist, val both: Boolean) : Live

@Rule
fun Stamina.company(friend: Protagonist, tired: Tired?): Company = Company(runner, friend, tired != null)

@Rule
suspend fun Added<Stamina>.rested() {
    check(value.left > 0)
}

fun main(args: Array<String>) {
    val runner = Protagonist(PrincipalId("minecraft", "alex"))
    val writer: LiveWriter<Stepped> = Stepped_staminaHandler()
    val id = "a0000000000000000000000000000887"

    check(writer.declaration == id)
    check(writer.write(Stepped(runner, 3.0), emptyList()) == Stamina(runner, 3.0))
    check(writer.write(Stepped(runner, -1.0), emptyList()) == null)

    val rest = BreathEveryBreath_restHandler()
    check(rest.params.map { it::class } == listOf(Param.Identity::class, Param.Subscription::class))
    check(rest.write(Breath(EveryBreath), listOf(runner, EveryBreath)) == Stamina(runner, 1.0))

    val company = Stamina_companyRule()
    check(company.receiver == typeOf<Stamina>() && company.result == typeOf<Company>())
    check(company.inputs.map { it.name to it.optional } == listOf("friend" to false, "tired" to true))
    val worked = listOf<suspend () -> Live?>({ Stamina_tiredRule().run(Stamina(runner, 3.0), emptyList()) }, { company.run(Stamina(runner, 9.0), listOf(runner, null)) })
    val answers = mutableListOf<Live?>()
    worked.forEach { it.startCoroutine(Continuation(EmptyCoroutineContext) { answer -> answers += answer.getOrThrow() }) }
    check(answers == listOf(Tired(runner, 3.0), Company(runner, runner, false)))

    val key: LiveKey<Stamina> = StaminaKey(runner = runner)
    check(StaminaLiveShape().key(Stamina(runner, 3.0)) == key)
    check(key == LiveKey<Stamina>(id, mapOf("runner" to runner)))
    check(AddedStamina_restedHandler().subscription == HandlerSubscription.Object(StoredSubscription(id)))

    val reader = StaminaGeneratedLiveReader().functions.single()
    check(reader.name == "stamina")
    check(reader.signature.context.single().name == "runner" && reader.signature.parameters.isEmpty())
    val all = checkNotNull(reader.live?.all) { "a creator reads the stamina of everyone as `stamina.all`" }
    check(all.live != null && all.signature.context.isEmpty() && all.signature.parameters.isEmpty())
    val stamina = TypeTemplate.createNamed(definition = StaminaDefinition.id, arguments = emptyList())
    check(all.signature.result == TypeTemplate.createNamed(definition = StandardTypes.list, arguments = listOf(stamina)))
    check(Added(StoredSubscription(id), runner, Stamina(runner, 1.0), Because.Tracking).value.left == 1.0)
}

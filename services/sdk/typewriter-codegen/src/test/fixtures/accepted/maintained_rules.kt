@file:OptIn(com.typewritermc.authoring.GeneratedSdkApi::class)

package fixture

import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.events.Rule
import com.typewritermc.events.RuleBindings
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleSlot
import com.typewritermc.events.Context
import com.typewritermc.events.ResourceReader
import com.typewritermc.events.Values
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.Key
import com.typewritermc.stored.Stored
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import kotlinx.coroutines.runBlocking
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ValuePath
import kotlin.reflect.typeOf

@TypewriterType(id = "a0000000000000000000000000000881")
data class Balance(@Key val player: Protagonist, val amount: Int) : Stored

@TypewriterType(id = "a0000000000000000000000000000882")
data class Given(@Key val player: Protagonist) : Stored

@TypewriterType(id = "a0000000000000000000000000000883")
data class Owed(@Key val player: Protagonist) : Stored

@TypewriterType(id = "a0000000000000000000000000000885")
data class Reward(val enabled: Boolean) : Resource

@Rule
suspend fun Values<Reward>.entitled(player: Protagonist): Owed? = if (enabled()) Owed(player) else null

@Rule
context(multiplier: Multiplier)
suspend fun Balance.reward(player: Protagonist, given: Given?): Owed? =
    if (amount >= 10 * multiplier.value && given == null) Owed(player) else null

interface Multiplier { val value: Int }

fun main(args: Array<String>) = runBlocking {
    val player = Protagonist(PrincipalId("minecraft", "alex"))
    val rule = Balance_rewardRule()
    val multiplier = object : Multiplier { override val value = 1 }
    val provider = object : RuleProvider {
        override val id = "multiplier"
        override val inputs = emptyList<com.typewritermc.events.RuleInput>()
        override val result = typeOf<Multiplier>()
        override suspend fun resolve(values: List<Any?>): Any = multiplier
    }
    val bindings = RuleBindings(listOf(provider)).link(
        rule.inputs,
        listOf(RuleSlot("player", typeOf<Protagonist>()), RuleSlot("given", typeOf<Given?>())),
        pure = true,
    )
    val missing = checkNotNull(bindings.resolve(mapOf("player" to player)))
    val fulfilled = checkNotNull(bindings.resolve(mapOf("player" to player, "given" to Given(player))))
    check(rule.run(Balance(player, 10), missing) == Owed(player))
    check(rule.run(Balance(player, 10), fulfilled) == null)
    check(rule.run(Balance(player, 9), missing) == null)
    val scope = object : Values<Reward> {
        override val resource = ResourceIdentity<Reward>(ResourceId("reward"))
        override val subject = player
        override val context = Context.EMPTY
        override val reader = object : ResourceReader {
            override suspend fun read(scope: Values<*>, path: ValuePath): Any = true
            override suspend fun has(scope: Values<*>, path: ValuePath) = true
            override suspend fun items(scope: Values<*>, path: ValuePath) = emptyList<ItemId>()
        }
    }
    check(ValuesReward_entitledRule().resourceMatch != null)
    check(ValuesReward_entitledRule().run(scope, listOf(player)) == Owed(player))
}

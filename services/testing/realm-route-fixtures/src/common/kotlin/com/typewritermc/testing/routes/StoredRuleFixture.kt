package com.typewritermc.testing.routes

import com.typewritermc.events.Rule
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.Key
import com.typewritermc.stored.Stored
import com.typewritermc.types.TypewriterType
import kotlin.reflect.typeOf

@TypewriterType(id = "a0000000000000000000000000000911")
data class FixtureBalance(
    @Key val player: Protagonist,
    val amount: Int,
) : Stored

@TypewriterType(id = "a0000000000000000000000000000912")
data class FixtureGiven(
    @Key val player: Protagonist,
) : Stored

@TypewriterType(id = "a0000000000000000000000000000913")
data class FixtureOwed(
    @Key val player: Protagonist,
) : Stored

@TypewriterType(id = "a0000000000000000000000000000914")
data class FixtureRewardThreshold(
    @Key val player: Protagonist,
    val amount: Int,
) : Stored

interface FixtureRewardPolicy {
    val minimum: Int
}

class FixtureRewardPolicyProvider : RuleProvider {
    override val id = "fixture-reward-policy"
    override val inputs = listOf(RuleInput("threshold", typeOf<FixtureRewardThreshold?>()))
    override val result = typeOf<FixtureRewardPolicy>()

    override suspend fun resolve(values: List<Any?>): Any =
        object : FixtureRewardPolicy {
            override val minimum = (values.single() as? FixtureRewardThreshold)?.amount ?: 10
        }
}

@Rule
context(policy: FixtureRewardPolicy)
suspend fun FixtureBalance.reward(
    player: Protagonist,
    given: FixtureGiven?,
): FixtureOwed? = if (amount >= policy.minimum && given == null) FixtureOwed(player) else null

@TypewriterType(id = "a0000000000000000000000000000940")
data class FixtureEntitlement(
    val enabled: Boolean = true,
    val unrelated: Boolean = false,
) : com.typewritermc.authoring.CompilationUnit,
    com.typewritermc.authoring.RealmSection

@TypewriterType(id = "a0000000000000000000000000000941")
data class FixtureEligible(
    @Key val resource: com.typewritermc.identity.ResourceIdentity<FixtureEntitlement>,
    @Key val player: Protagonist,
) : Stored

object FixtureRuleRuns {
    private val counts =
        java.util.concurrent
            .ConcurrentHashMap<
                Pair<com.typewritermc.identity.ResourceIdentity<*>, Protagonist>,
                java.util.concurrent.atomic.AtomicInteger,
            >()

    fun record(
        resource: com.typewritermc.identity.ResourceIdentity<*>,
        player: Protagonist,
    ) {
        counts
            .computeIfAbsent(resource to player) {
                java.util.concurrent.atomic
                    .AtomicInteger()
            }.incrementAndGet()
    }

    fun calls(
        resource: com.typewritermc.identity.ResourceIdentity<*>,
        player: Protagonist,
    ): Int = counts[resource to player]?.get() ?: 0
}

@Rule
suspend fun com.typewritermc.events.Values<FixtureEntitlement>.eligibility(player: Protagonist): FixtureEligible? {
    FixtureRuleRuns.record(resource, player)
    return if (enabled()) FixtureEligible(resource, player) else null
}

@TypewriterType(id = "a0000000000000000000000000000942")
data class FixtureEntryOwed(
    @Key val resource: com.typewritermc.identity.ResourceIdentity<FixtureGraphEntry>,
    @Key val player: Protagonist,
) : Stored

@Rule
suspend fun com.typewritermc.events.Values<FixtureGraphEntry>.entryReward(player: Protagonist): FixtureEntryOwed =
    FixtureEntryOwed(resource, player)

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
data class FixtureBalance(@Key val player: Protagonist, val amount: Int) : Stored

@TypewriterType(id = "a0000000000000000000000000000912")
data class FixtureGiven(@Key val player: Protagonist) : Stored

@TypewriterType(id = "a0000000000000000000000000000913")
data class FixtureOwed(@Key val player: Protagonist) : Stored

@TypewriterType(id = "a0000000000000000000000000000914")
data class FixtureRewardThreshold(@Key val player: Protagonist, val amount: Int) : Stored

interface FixtureRewardPolicy { val minimum: Int }

class FixtureRewardPolicyProvider : RuleProvider {
    override val id = "fixture-reward-policy"
    override val inputs = listOf(RuleInput("threshold", typeOf<FixtureRewardThreshold?>()))
    override val result = typeOf<FixtureRewardPolicy>()
    override suspend fun resolve(values: List<Any?>): Any = object : FixtureRewardPolicy {
        override val minimum = (values.single() as? FixtureRewardThreshold)?.amount ?: 10
    }
}

@Rule
context(policy: FixtureRewardPolicy)
suspend fun FixtureBalance.reward(player: Protagonist, given: FixtureGiven?): FixtureOwed? =
    if (amount >= policy.minimum && given == null) FixtureOwed(player) else null

package com.typewritermc.events

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlin.reflect.KType
import kotlin.reflect.typeOf

val RuleResultsTest by testSuite {
    val rule =
        object : MaintainedRule<String, Int> {
            override val id = "length"
            override val receiver = typeOf<String>()
            override val inputs = emptyList<RuleInput>()
            override val result = typeOf<Int>()

            override suspend fun run(
                receiver: String,
                values: List<Any?>,
            ): Int = receiver.length
        }

    test("an ordinary pure rule composes as a dependency using the actual supplied receiver") {
        val results = RuleResults(listOf(rule), listOf(ComputedResultPolicy))
        val providers = results.install(listOf(ComputedRules())).providers
        val bound = RuleBindings(providers).link(listOf(RuleInput("length", typeOf<Int>())), listOf(RuleSlot("text", typeOf<String>())))
        bound.resolve(mapOf("text" to "ready")) shouldBe listOf(5)
    }

    test("a specific result policy selects its host instead of the ordinary value fallback") {
        val policy =
            object : RuleResultPolicy {
                override val id = "persistent-number"
                override val host = StoredRuleHost::class

                override fun accepts(result: KType): Boolean = result == typeOf<Int>()
            }
        val results = RuleResults(listOf(rule), listOf(ComputedResultPolicy, policy))
        results.forHost(StoredRuleHost::class) shouldBe listOf(rule)
        results.forHost(ComputedRuleHost::class) shouldBe emptyList()
        results.install(listOf(ComputedRules())).providers shouldBe emptyList()
    }

    test("ambiguous ownership and missing ownership fail before a host can execute a rule") {
        val policy =
            object : RuleResultPolicy {
                override val id = "first"
                override val host = StoredRuleHost::class

                override fun accepts(result: KType): Boolean = true
            }
        val other =
            object : RuleResultPolicy by policy {
                override val id = "second"
            }
        shouldThrow<RuleLinkException> { RuleResults(listOf(rule), listOf(policy, other)) }.message shouldBe
            "Ambiguous result policies for length: first, second"
        shouldThrow<RuleLinkException> { RuleResults(listOf(rule), emptyList()) }.message shouldBe
            "No result policy owns length: kotlin.Int"
    }

    test("a retained result cannot fall back to ordinary dependency evaluation when its owner is missing") {
        val retained =
            object : MaintainedRule<String, ReservedResult> {
                override val id = "retained"
                override val receiver = typeOf<String>()
                override val inputs = emptyList<RuleInput>()
                override val result = typeOf<ReservedResult>()

                override suspend fun run(
                    receiver: String,
                    values: List<Any?>,
                ) = ReservedResult()
            }
        shouldThrow<RuleLinkException> { RuleResults(listOf(retained), listOf(ComputedResultPolicy)) }
            .message shouldBe "No result policy owns retained: com.typewritermc.events.ReservedResult"
    }

    test("a failing provider registration releases the host resources it already acquired") {
        var active = false
        val policy =
            object : RuleResultPolicy {
                override val id = "hosted"
                override val host = TestResultHost::class

                override fun accepts(result: KType): Boolean = true
            }
        val host =
            object : TestResultHost {
                override fun install(rules: List<MaintainedRule<*, *>>): RuleResultRegistration {
                    active = true
                    return object : RuleResultRegistration {
                        override val providers: List<RuleProvider> get() = error("Provider registration failed")

                        override fun close() {
                            active = false
                        }
                    }
                }
            }
        shouldThrow<IllegalStateException> { RuleResults(listOf(rule), listOf(policy)).install(listOf(host)) }
            .message shouldBe "Provider registration failed"
        active shouldBe false
    }

    test("an ordinary pure dependency cannot acquire an effect capability through its inputs") {
        val pure =
            object : MaintainedRule<String, Int> {
                override val id = "pure"
                override val receiver = typeOf<String>()
                override val inputs = listOf(RuleInput("capability", typeOf<Long>()))
                override val result = typeOf<Int>()

                override suspend fun run(
                    receiver: String,
                    values: List<Any?>,
                ): Int = receiver.length
            }
        val effect =
            object : RuleProvider {
                override val id = "effect"
                override val inputs = emptyList<RuleInput>()
                override val result = typeOf<Long>()
                override val effectful = true

                override suspend fun resolve(values: List<Any?>): Any = error("An effect must not be resolved")
            }
        val providers = RuleResults(listOf(pure), listOf(ComputedResultPolicy)).install(listOf(ComputedRules())).providers + effect
        shouldThrow<RuleLinkException> {
            RuleBindings(providers).link(listOf(RuleInput("answer", typeOf<Int>())), listOf(RuleSlot("text", typeOf<String>())))
        }.message shouldBe "Pure rule input capability requires effect provider effect"
    }
}

private class ReservedResult : RetainedResult

private interface TestResultHost : RuleResultHost

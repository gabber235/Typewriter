package com.typewritermc.events

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.flow.MutableStateFlow
import kotlin.reflect.typeOf

val RuleBindingsTest by testSuite {
    test("a named role selects the right value when two direct slots share a type") {
        val plan =
            RuleBindings(emptyList()).link(
                listOf(RuleInput("defender", typeOf<String>())),
                listOf(RuleSlot("attacker", typeOf<String>()), RuleSlot("defender", typeOf<String>())),
            )
        plan.resolve(mapOf("attacker" to "alex", "defender" to "steve")) shouldBe listOf("steve")
    }

    test("a nearer direct value precedes an outer value with a matching name") {
        val plan =
            RuleBindings(emptyList()).link(
                listOf(RuleInput("player", typeOf<String>())),
                listOf(RuleSlot("player", typeOf<String>(), distance = 1), RuleSlot("local", typeOf<String>())),
            )
        plan.resolve(mapOf("player" to "outer", "local" to "nearest")) shouldBe listOf("nearest")
    }

    test("required absence excludes a call while optional absence still permits it") {
        val slots = listOf(RuleSlot("player", typeOf<String>()))
        RuleBindings(emptyList())
            .link(listOf(RuleInput("player", typeOf<String>())), slots)
            .resolve(emptyMap()) shouldBe null
        RuleBindings(emptyList())
            .link(listOf(RuleInput("player", typeOf<String?>())), slots)
            .resolve(emptyMap()) shouldBe listOf(null)
    }

    test("a declared provider composes a value from the nearest direct input") {
        val provider =
            object : RuleProvider {
                override val id = "length"
                override val inputs = listOf(RuleInput("text", typeOf<String>()))
                override val result = typeOf<Int>()

                override suspend fun resolve(values: List<Any?>): Any = (values.single() as String).length
            }
        val plan =
            RuleBindings(listOf(provider)).link(
                listOf(RuleInput("length", typeOf<Int>())),
                listOf(RuleSlot("outer", typeOf<String>(), 1), RuleSlot("inner", typeOf<String>())),
            )
        plan.resolve(mapOf("outer" to "longer", "inner" to "abc")) shouldBe listOf(3)
    }

    test("ambiguous roles are rejected before invoking a function") {
        val error =
            shouldThrow<RuleLinkException> {
                RuleBindings(emptyList()).link(
                    listOf(RuleInput("player", typeOf<String>())),
                    listOf(RuleSlot("attacker", typeOf<String>()), RuleSlot("defender", typeOf<String>())),
                )
            }
        error.message shouldBe "Ambiguous input player: attacker, defender"
    }

    test("provider cycles are diagnosed with the dependency path") {
        val provider =
            object : RuleProvider {
                override val id = "recursive"
                override val inputs = listOf(RuleInput("next", typeOf<String>()))
                override val result = typeOf<String>()

                override suspend fun resolve(values: List<Any?>): Any = error("A cycle cannot run")
            }
        val error =
            shouldThrow<RuleLinkException> {
                RuleBindings(listOf(provider)).link(listOf(RuleInput("value", typeOf<String>())), emptyList())
            }
        error.message shouldBe "Provider cycle: recursive -> recursive"
    }

    test("a maintained invocation cannot acquire an effect capability") {
        val error =
            shouldThrow<RuleLinkException> {
                RuleBindings(emptyList()).link(
                    listOf(RuleInput("chat", typeOf<HasChat>())),
                    listOf(RuleSlot("chat", typeOf<HasChat>(), effectful = true)),
                    use = RuleUse.Maintained,
                )
            }
        error.message shouldBe "Pure rule input chat requires an effect capability"
    }

    listOf(
        Triple("effectful", RuleUse.Sample, "Live writer input value requires effect provider outer"),
        Triple("effectful", RuleUse.Handler, null),
        Triple("sampled", RuleUse.Maintained, "Pure rule input value requires sampled provider outer"),
        Triple("sampled", RuleUse.Sample, null),
        Triple("tracked", RuleUse.Maintained, null),
    ).forEach { (kind, use, refusal) ->
        test("what a $kind provider gives ${if (refusal == null) "is allowed" else "is refused"} for $use") {
            val outer =
                object : RuleProvider {
                    override val id = "outer"
                    override val inputs = emptyList<RuleInput>()
                    override val result = typeOf<Int>()
                    override val effectful = kind == "effectful"
                    override val sampled = kind == "sampled"

                    override suspend fun resolve(values: List<Any?>): Any = 1
                }
            val link = { RuleBindings(listOf(outer)).link(listOf(RuleInput("value", typeOf<Int>())), emptyList(), use = use) }

            if (refusal ==
                null
            ) {
                link().resolve(emptyMap()) shouldBe listOf(1)
            } else {
                shouldThrow<RuleLinkException> { link() }.message shouldBe refusal
            }
        }
    }

    test("partial selection excludes known absence and keeps an unknown occurrence possible") {
        val plan =
            RuleBindings(emptyList()).link(
                listOf(RuleInput("player", typeOf<String>())),
                listOf(RuleSlot("player", typeOf<String>())),
            )
        plan.possible(emptyMap()) shouldBe true
        plan.possible(mapOf("player" to null)) shouldBe false
        plan.possible(mapOf("player" to "online")) shouldBe true
    }

    test("a binding snapshot distinguishes pending keys from absent keys and ready keys") {
        val plan =
            RuleBindings(emptyList()).link(
                listOf(RuleInput("player", typeOf<String>())),
                listOf(RuleSlot("player", typeOf<String>())),
            )
        plan.peek(emptyMap()) shouldBe RuleAnswer.Pending
        plan.peek(mapOf("player" to null)) shouldBe RuleAnswer.Ready(null)
        plan.peek(mapOf("player" to "online")) shouldBe RuleAnswer.Ready(listOf("online"))
    }

    test("source selection observes declared availability without resolving a provider") {
        val provider =
            object : RuleProvider {
                override val id = "available"
                override val inputs = listOf(RuleInput("name", typeOf<String>()))
                override val result = typeOf<Int>()

                override fun peek(values: List<Any?>) = RuleAnswer.Ready(if (values.single() == "ready") 1 else null)

                override suspend fun resolve(values: List<Any?>): Any = error("Source selection cannot invoke a provider")
            }
        val plan =
            RuleBindings(listOf(provider)).link(
                listOf(RuleInput("value", typeOf<Int>())),
                listOf(RuleSlot("name", typeOf<String>())),
            )
        plan.possible(emptyMap()) shouldBe true
        plan.possible(mapOf("name" to "ready")) shouldBe true
        plan.possible(mapOf("name" to "missing")) shouldBe false
    }
    test("source selection passes ready values through composed providers and preserves pending") {
        val version = MutableStateFlow<RuleAnswer<String>>(RuleAnswer.Pending)
        val size =
            object : RuleProvider {
                override val id = "size"
                override val inputs = listOf(RuleInput("text", typeOf<String>()))
                override val result = typeOf<Int>()
                override val state = version

                override fun peek(values: List<Any?>): RuleAnswer<Any?> = RuleAnswer.Ready((values.single() as String).length)

                override suspend fun resolve(values: List<Any?>): Any = error("Selection does not resolve")
            }
        val eligible =
            object : RuleProvider {
                override val id = "eligible"
                override val inputs = listOf(RuleInput("size", typeOf<Int>()))
                override val result = typeOf<Boolean>()

                override fun peek(values: List<Any?>) = RuleAnswer.Ready(if ((values.single() as Int) >= 5) true else null)

                override suspend fun resolve(values: List<Any?>): Any = error("Selection does not resolve")
            }
        val plan =
            RuleBindings(listOf(size, eligible)).link(
                listOf(RuleInput("eligible", typeOf<Boolean>())),
                listOf(RuleSlot("text", typeOf<String>())),
            )
        plan.possible(mapOf("text" to "abc")) shouldBe true
        version.value = RuleAnswer.Ready("loaded-0")
        plan.possible(mapOf("text" to "abc")) shouldBe false
        plan.possible(mapOf("text" to "hello")) shouldBe true
    }
}

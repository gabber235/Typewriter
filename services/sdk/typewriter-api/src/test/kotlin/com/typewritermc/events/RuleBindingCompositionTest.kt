package com.typewritermc.events

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlin.reflect.typeOf

val RuleBindingCompositionTest by testSuite {
    test("a changed earlier binding cancels an obsolete later read and resolves the new key") {
        coroutineScope {
            val version = MutableStateFlow<RuleAnswer<String>>(RuleAnswer.Ready("first"))
            val entered = CompletableDeferred<Unit>()
            val oldAnswer = CompletableDeferred<String>()
            val key =
                object : RuleProvider {
                    override val id = "key"
                    override val inputs = emptyList<RuleInput>()
                    override val result = typeOf<Int>()
                    override val state = version

                    override suspend fun resolve(values: List<Any?>): Any = if (version.value == RuleAnswer.Ready("first")) 1 else 2
                }
            val value =
                object : RuleProvider {
                    override val id = "value"
                    override val inputs = listOf(RuleInput("key", typeOf<Int>()))
                    override val result = typeOf<String>()

                    override suspend fun resolve(values: List<Any?>): Any {
                        if (values.single() == 2) return "second"
                        entered.complete(Unit)
                        return oldAnswer.await()
                    }
                }
            val registry = RuleBindings(listOf(key, value))
            val earlier = registry.link(listOf(RuleInput("key", typeOf<Int>())), emptyList())
            val alias = RuleSlot("key", typeOf<Int>(), distance = -1)
            val bound = registry.linkAfter(earlier, listOf(alias), listOf(RuleInput("value", typeOf<String>())), listOf(alias))
            val run = async { bound.resolve(emptyMap()) }
            entered.await()
            version.value = RuleAnswer.Ready("second")
            run.await() shouldBe listOf(2, "second")
        }
    }

    test("a bound lexical alias cannot hide an effect capability from a pure dependency") {
        val pure =
            object : RuleProvider {
                override val id = "pure"
                override val inputs = listOf(RuleInput("token", typeOf<Long>()))
                override val result = typeOf<Int>()
                override val pureInputs = true

                override suspend fun resolve(values: List<Any?>): Any = error("Effect capability must be rejected during linking")
            }
        val registry = RuleBindings(listOf(pure))
        val earlier = registry.link(listOf(RuleInput("token", typeOf<Long>())), listOf(RuleSlot("outer", typeOf<Long>(), effectful = true)))
        val alias = RuleSlot("token", typeOf<Long>(), distance = -1)
        shouldThrow<RuleLinkException> {
            registry.linkAfter(earlier, listOf(alias), listOf(RuleInput("value", typeOf<Int>())), listOf(alias))
        }.message shouldBe "Pure rule input token requires an effect capability"
    }
}

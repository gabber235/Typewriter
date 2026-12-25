package com.typewritermc.events

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlin.reflect.typeOf

val RuleProviderStateTest by testSuite {
    test("a disconnected provider is pending rather than an absent value") {
        val version = MutableStateFlow<RuleAnswer<String>>(RuleAnswer.Pending)
        val provider =
            object : RuleProvider {
                override val id = "availability"
                override val inputs = emptyList<RuleInput>()
                override val result = typeOf<Int>()
                override val state = version

                override fun peek(values: List<Any?>) = RuleAnswer.Ready(9)

                override suspend fun resolve(values: List<Any?>): Any {
                    check(version.value is RuleAnswer.Ready) { "A disconnected provider cannot resolve" }
                    return 9
                }
            }
        val bound = bindState(provider)
        bound.peek(emptyMap()) shouldBe RuleAnswer.Pending
        bound.resolveAnswer(emptyMap()) shouldBe RuleAnswer.Pending
        version.value = RuleAnswer.Ready("connected-0")
        bound.resolveAnswer(emptyMap()) shouldBe RuleAnswer.Ready(listOf(9))
    }

    test("an answer produced across a provider version change is retried rather than published") {
        coroutineScope {
            val version = MutableStateFlow<RuleAnswer<String>>(RuleAnswer.Ready("first"))
            val entered = CompletableDeferred<Unit>()
            val answer = CompletableDeferred<Int>()
            val provider =
                object : RuleProvider {
                    override val id = "changing"
                    override val inputs = emptyList<RuleInput>()
                    override val result = typeOf<Int>()
                    override val state = version

                    override suspend fun resolve(values: List<Any?>): Any {
                        entered.complete(Unit)
                        return answer.await()
                    }
                }
            val bound = bindState(provider)
            val run = async { bound.resolveAnswer(emptyMap()) }
            entered.await()
            version.value = RuleAnswer.Ready("second")
            run.await() shouldBe RuleAnswer.Pending
            answer.complete(8)
            bound.resolveAnswer(emptyMap()) shouldBe RuleAnswer.Ready(listOf(8))
        }
    }

    test("a stale absence snapshot cannot suppress source demand") {
        val version = MutableStateFlow<RuleAnswer<String>>(RuleAnswer.Ready("first"))
        val provider =
            object : RuleProvider {
                override val id = "snapshot"
                override val inputs = emptyList<RuleInput>()
                override val result = typeOf<Int>()
                override val state = version

                override fun peek(values: List<Any?>): RuleAnswer<Any?> {
                    version.value = RuleAnswer.Ready("second")
                    return RuleAnswer.Ready(null)
                }

                override suspend fun resolve(values: List<Any?>): Any = 8
            }
        bindState(provider).peek(emptyMap()) shouldBe RuleAnswer.Pending
    }

    test("an excluded match records only the mutable providers actually read before absence") {
        val absentVersion = MutableStateFlow<RuleAnswer<String>>(RuleAnswer.Ready("absent-0"))
        val unavailable = MutableStateFlow<RuleAnswer<String>>(RuleAnswer.Pending)
        val absent =
            object : RuleProvider {
                override val id = "absent"
                override val inputs = emptyList<RuleInput>()
                override val result = typeOf<String>()
                override val state = absentVersion

                override suspend fun resolve(values: List<Any?>): Any? = null
            }
        val unread =
            object : RuleProvider {
                override val id = "unread"
                override val inputs = emptyList<RuleInput>()
                override val result = typeOf<Int>()
                override val state = unavailable

                override suspend fun resolve(values: List<Any?>): Any = error("An excluded match must not consult this provider")
            }
        val bound =
            RuleBindings(listOf(absent, unread)).link(
                listOf(RuleInput("absent", typeOf<String>()), RuleInput("unread", typeOf<Int>())),
                emptyList(),
            )
        val resolution = bound.resolveTracked(emptyMap())
        resolution.answer shouldBe RuleAnswer.Ready(null)
        resolution.missing shouldBe RuleInput("absent", typeOf<String>())
        resolution.providers shouldBe mapOf("absent" to RuleAnswer.Ready("absent-0"))
    }

    test("an invocation suspends at disconnected input resolution and continues when it reconnects") {
        coroutineScope {
            val version = MutableStateFlow<RuleAnswer<String>>(RuleAnswer.Pending)
            val provider =
                object : RuleProvider {
                    override val id = "reconnecting"
                    override val inputs = emptyList<RuleInput>()
                    override val result = typeOf<Int>()
                    override val state = version

                    override suspend fun resolve(values: List<Any?>): Any = 8
                }
            val run = async(start = CoroutineStart.UNDISPATCHED) { bindState(provider).resolve(emptyMap()) }
            run.isCompleted shouldBe false
            version.value = RuleAnswer.Ready("connected-0")
            run.await() shouldBe listOf(8)
        }
    }
}

private fun bindState(provider: RuleProvider): BoundRuleInputs =
    RuleBindings(listOf(provider)).link(listOf(RuleInput("value", typeOf<Int>())), emptyList())

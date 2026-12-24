package com.typewritermc.engine.live

import com.typewritermc.discovery.runExtension
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.MayBeSlow
import com.typewritermc.events.MaintainedRule
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleLinkException
import com.typewritermc.events.ruleKeyType
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Identity
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.stored.Because
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.coroutines.Continuation
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.coroutines.intrinsics.COROUTINE_SUSPENDED
import kotlin.coroutines.intrinsics.startCoroutineUninterceptedOrReturn
import kotlin.reflect.KType

/**
 * A live type a [rule] works out from the live values it takes, for the keys something reads. It runs again only when
 * one of them changed. A required value that is absent makes the result absent for the same reason; a rule that gives
 * null says there is none.
 *
 * The engine makes one per rule, so this is no engine part like a [ComputedLive]: those are found and built on their own.
 */
internal class LiveDerive(
    private val rule: MaintainedRule<*, *>,
    shapes: List<LiveShape<*>>,
) : WorkedOut {
    private val shapes = shapes.associateBy { it.type }

    @Suppress("UNCHECKED_CAST")
    private val shape = shapeOf(rule.result) as LiveShape<Live>
    private val receiver = valueOf(rule.receiver, optional = false)
    private val inputs =
        rule.inputs.map { input ->
            this.shapes[input.type.ruleKeyType()]?.let { valueOf(it, input.optional) }
                ?: keyFor(input)
        }

    override val name: String get() = "The live rule ${rule.id}"
    override val declaration: String get() = shape.declaration

    override fun query(key: LiveKey<Live>): Query<EngineState, LiveAnswer<Live>> = Derived(this, key)

    context(reads: QueryReads<EngineState>)
    private fun derive(key: LiveKey<Live>): LiveAnswer<Live> {
        val values =
            (listOf(receiver) + inputs).map { input ->
                when (input) {
                    is Input.Key -> {
                        key.identities.getValue(input.name)
                    }

                    is Input.Value -> {
                        when (val answer = reads.read(LiveValue(input.keyIn(key)))) {
                            is LiveAnswer.Present -> answer.value
                            is LiveAnswer.Absent -> if (input.optional) null else return answer
                        }
                    }
                }
            }
        return runExtension({ said(key, run(checkNotNull(values.first()), values.drop(1))) }) { failure ->
            log.log(Level.WARNING, "$name failed for ${key.identities}, so it has no value.", failure)
            LiveAnswer.Absent(Because.Tracking)
        }
    }

    private fun said(
        key: LiveKey<Live>,
        value: Live?,
    ): LiveAnswer<Live> {
        if (value == null) return LiveAnswer.Absent(Because.Value)
        val about = shape.key(value)
        check(about == key) { "It gave a value of ${about.identities} instead" }
        return LiveAnswer.Present(value)
    }

    /** KSP accepts only a rule that cannot suspend, so it answers at once. */
    @Suppress("UNCHECKED_CAST")
    private fun run(
        receiver: Any,
        values: List<Any?>,
    ): Live? {
        val call: suspend () -> Any? = { (rule as MaintainedRule<Any, Any>).run(receiver, values) }
        val answer = call.startCoroutineUninterceptedOrReturn(Continuation(EmptyCoroutineContext) {})
        check(answer !== COROUTINE_SUSPENDED) { "A live rule cannot suspend" }
        return answer as Live?
    }

    private fun shapeOf(type: KType): LiveShape<*> =
        shapes[type.ruleKeyType()] ?: throw RuleLinkException("$name uses $type, which is no live type of this engine")

    private fun valueOf(
        type: KType,
        optional: Boolean,
    ) = valueOf(shapeOf(type), optional)

    private fun valueOf(
        read: LiveShape<*>,
        optional: Boolean,
    ) = Input.Value(read.declaration, read.inputs.associate { it.name to keyFor(it, read.inputs).name }, optional)

    /** The key of the result that [input] stands for: the one of its name, or the only one of its kind. */
    private fun keyFor(
        input: RuleInput,
        beside: List<RuleInput> = rule.inputs,
    ): Input.Key {
        val kind = input.type.ruleKeyType()
        val alike = shape.inputs.filter { it.type.ruleKeyType() == kind }
        val key =
            alike.firstOrNull { it.name == input.name }
                ?: alike.singleOrNull()?.takeIf { beside.count { it.type.ruleKeyType() == kind } == 1 }
                ?: throw RuleLinkException("$name needs ${input.name}, which ${shape.type} has no key for")
        return Input.Key(key.name)
    }

    private sealed interface Input {
        class Key(
            val name: String,
        ) : Input

        /** The live value whose keys are the result's keys named in [keys]. */
        class Value(
            private val declaration: String,
            private val keys: Map<String, String>,
            val optional: Boolean,
        ) : Input {
            fun keyIn(result: LiveKey<*>): LiveKey<Live> = LiveKey(declaration, keys.mapValues { result.identities.getValue(it.value) })
        }
    }

    /** One derived value. It runs an extension's rule, so only a worker works it out. */
    private data class Derived(
        val derive: LiveDerive,
        val key: LiveKey<Live>,
    ) : Query<EngineState, LiveAnswer<Live>>,
        MayBeSlow {
        context(reads: QueryReads<EngineState>)
        override fun compute(): LiveAnswer<Live> = derive.derive(key)
    }

    private companion object {
        val log: Logger = Logger.getLogger(LiveDerive::class.java.name)
    }
}

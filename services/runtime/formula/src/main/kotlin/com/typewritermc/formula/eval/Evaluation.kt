package com.typewritermc.formula.eval

import com.typewritermc.discovery.ReportedAnswer
import com.typewritermc.discovery.ReportedKey
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.FormulaLimits
import com.typewritermc.formula.check.CheckedBinding
import com.typewritermc.formula.check.CheckedExpression
import com.typewritermc.formula.check.ReadAs
import com.typewritermc.identity.Engine
import com.typewritermc.identity.InstancePath
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.types.EvaluationValues
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.Ref
import com.typewritermc.types.RelationshipEndpoint
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import java.time.Clock
import kotlin.random.Random
import kotlin.time.Instant

/** What evaluating one formula gave. */
sealed interface Evaluation<out T> {
    data class Value<T>(
        val value: T,
    ) : Evaluation<T>

    /** The evaluation failed for [reason]; [at] is the formula that failed. */
    data class Failed(
        val at: ValueLocation,
        val reason: FormulaFailure,
        val defaultsOf: NamedTypeUse? = null,
    ) : Evaluation<Nothing>

    /** The formula has problems, or needs a context the realm lacks, so it was not run. Not an error. */
    data object NotEvaluated : Evaluation<Nothing>
}

/**
 * What stops one evaluation. Thrown through the interpreter and every provider call, and turned into
 * [Evaluation.Failed] at the evaluation's boundary. It carries no stack trace: it is control flow. [cause] is what a
 * provider threw, when the failure came from one.
 */
class FailedEvaluation(
    val reason: FormulaFailure,
    cause: Throwable? = null,
    val origin: Evaluation.Failed? = null,
) : RuntimeException(reason.toString(), cause, false, false)

/**
 * A read that has no answer yet. It stops the evaluation without a result, so nobody can take a value that is still
 * loading for a failure, null or false. It passes every provider call unchanged, also one that catches what its lambda
 * throws.
 */
open class NoAnswerYet(
    message: String,
) : IllegalStateException(message)

/**
 * A function value: a lambda, a local function, a function Definition's body or a provider function used as a value.
 * It holds no graph frame: its body runs in the environment of whoever calls it, so that caller records the body's
 * reads and reruns when they change. Plain data, so it compares by value for early cutoff. A local function names
 * itself as [self], so its body can call it without the value holding itself. Its names mean what is in the copies of
 * [path], where it was written, also when another copy calls it.
 */
data class FunctionValue(
    val tree: CheckedExpression,
    val parameters: List<CheckedBinding>,
    val captured: Map<String, Any?>,
    val at: ValueLocation,
    val self: String? = null,
    val path: InstancePath = InstancePath(),
)

/** A reference to [target], as evaluation holds one: the Kotlin Ref, whose endpoint type is erased at runtime. */
fun refTo(target: ResourceId): Ref<*, *> = Ref<RelationshipEndpoint<Resource, Resource>, Resource>(target)

/** The bounds of one evaluation: user function depth and the number of steps. */
data class EvaluationLimits(
    val maxDepth: Int = FormulaLimits.MAX_DEPTH,
    val maxSteps: Int = FormulaLimits.MAX_STEPS,
)

/** The time an evaluation that starts now runs at: whole milliseconds, as a stored moment keeps. */
fun Clock.evaluationTime(): Instant = Instant.fromEpochMilliseconds(millis())

/** What evaluation asks the world. In the realm every answer is a tracked read of the running query. */
interface EvaluationEnvironment : EvaluationValues {
    /** The value of [field] on the resource [resource]: a Var or function typed field stays deferred until resolved. */
    fun fieldOf(
        resource: ResourceId,
        field: String,
    ): Any?

    /**
     * What naming [resource] gives: its exported value, or a Ref to it when it exports nothing. A variable gives what is
     * kept for [keys], and takes every other key from where the formula runs. [asked] says which value of it, and without it
     * this gives the one that fits where the formula stands.
     */
    fun exported(
        resource: ResourceId,
        keys: Map<String, Any?> = emptyMap(),
        asked: ReadAs? = null,
    ): Any?

    /** The field or key called [name] of [thing], a thing of [variable]. [asked] is as for [exported]. */
    fun partOf(
        variable: ResourceId,
        thing: Any,
        name: String,
        asked: ReadAs? = null,
    ): Any? = error("What a thing has is read where stored data is.")

    /**
     * Every stored row of [variable], in an order that is the same wherever this runs. With [keys] or a [value], it can leave
     * out the rows that have others.
     */
    fun everyRow(
        variable: ResourceId,
        keys: Map<String, Any?>,
        value: Any?,
    ): List<Any?> = error("The rows of a variable are read where stored data is.")

    /** The uses of reusable books this runs in, outermost first. */
    val path: InstancePath get() = InstancePath()

    /** This, running in the copies of [path] instead. */
    fun at(path: InstancePath): EvaluationEnvironment = this

    /** Every use of the reusable [book] that the content of [from] can name, in an order that is the same wherever this runs. */
    fun everyUse(
        book: ResourceId,
        from: ResourceId,
    ): List<Any?> = error("The uses of a book are read where published content is.")

    /** The path of the copy of [resource] that is meant where this runs, which is empty for one in no reusable book. */
    fun pathOf(resource: ResourceId): InstancePath = InstancePath()

    /** What this engine knows of the live value of [key]. */
    fun <T : Live> live(key: LiveKey<T>): LiveAnswer<T> = error("Live values are read on an engine.")

    /** Every value of the live type [declaration] there is. */
    fun <T : Live> liveAll(declaration: String): List<T> = error("Live values are read on an engine.")

    /**
     * What the last report of [engine] says of the Kotlin [value] [about] is about, or null when it never reported or cannot
     * tell which values it has.
     */
    fun fact(
        about: ReportedKey,
        value: Any,
        engine: Engine,
    ): ReportedAnswer? = error("What servers report is read where stored data is.")

    /** The native binding of an applied type. */
    fun binding(type: TypeUse): NativeBinding<*>

    /**
     * A record of [type] from the fields a constructor call gave: a content record is its RecordValue at its expanded
     * type; a code record runs its Kotlin constructor, with omitted fields supplied by the checked catalog.
     */
    fun construct(
        type: TypeUse,
        fields: Map<String, Any?>,
    ): Any?

    /** Whether [value] is a value of [type], for `is`, `as?` and a `when` arm. */
    fun isA(
        value: Any?,
        type: TypeUse,
    ): Boolean

    /**
     * [value] as creator text, the body of the generic interpolate: forced; null and every scalar exactly as a rule
     * template shows it, a list as `[a, b]`, a map as `[k: v]`, a record as `Reward(gold = 5)`, a case by its name, a
     * Ref as its target's name.
     */
    fun display(value: Any?): String

    /** The time this evaluation runs at, in whole milliseconds. Throws [FailedEvaluation] with NoTime where there is none. */
    val now: Instant

    /** The random stream of what is evaluated here. Each roll draws the next number, and evaluating it again starts over. */
    val random: Random

    /** Stops a run whose answer can no longer be used, such as a stale revision. */
    fun ensureCurrent()
}

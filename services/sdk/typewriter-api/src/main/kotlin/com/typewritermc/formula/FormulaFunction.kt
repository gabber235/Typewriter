package com.typewritermc.formula

import com.typewritermc.discovery.ReportedAnswer
import com.typewritermc.discovery.ReportedKey
import com.typewritermc.identity.Engine
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.Because
import com.typewritermc.types.EvaluationValues
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.nullable
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.TypeParameter
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.random.Random
import kotlin.time.Instant

/**
 * One function formulas can call, generated from a `@TypewriterFormulaProvider` member or written by core.
 *
 * The signature uses the catalog's own type forms and never reaches a contract. Its context holds the receiver
 * first, named `this`; its parameters are what a call passes. Each type parameter is owned by a synthetic id,
 * `qualified("formula", "<provider>.<function>")`, so it cannot collide with a catalog definition's parameters.
 * [invoke] takes the evaluation values of the context slots, then of the parameters, and returns an evaluation value;
 * a parameter in [defaulted] may be [NotProvided], and the Kotlin default applies. What it [reads] beside them can change
 * its answer. [about] says in plain words what it gives, for the person who writes a formula. A generated one has the
 * first paragraph of the member's own documentation there, with the names of its parameters between backticks.
 */
@Suppress("LongParameterList") // Each thing a formula can know about one function.
class FormulaFunction(
    val name: String,
    val typeParameters: List<TypeParameter>,
    val signature: FunctionTypeTemplate,
    val defaulted: Set<String>,
    val reads: FunctionReads = FunctionReads(),
    val about: String? = null,
    val invoke: FormulaCall.(arguments: List<Any?>) -> Any?,
) {
    val live: LiveRead? get() = reads.live
    val reported: Boolean get() = reads.reported
    val readsTime: Boolean get() = EvaluationInput.Time in reads.inputs
    val rolls: Boolean get() = EvaluationInput.Random in reads.inputs

    /** For a read that can have no value, live or of a server's report, the same with null for none: what `.orNull` after it calls. */
    val orNull: FormulaFunction? by lazy {
        if (live == null && !reported) return@lazy null
        val nullable = signature.copy(result = signature.result as? TypeTemplate.NullableWrapper ?: signature.result.nullable())
        val reading = FunctionReads(live?.let { LiveRead() }, reads.inputs, reported, orNull = true)
        FormulaFunction(name, typeParameters, nullable, defaulted, reading, about) { arguments ->
            try {
                invoke(arguments)
            } catch (failure: FormulaFailureException) {
                if (failure.reason is FormulaFailure.NoValue) null else throw failure
            }
        }
    }

    override fun toString(): String = "FormulaFunction($name)"
}

/** What a function reads beside its arguments, so its answer can change while they stay the same. */
class FunctionReads(
    /** Set when it reads a live value, so its answer changes on its own and only a running engine has one. */
    val live: LiveRead? = null,
    /** What it takes from the evaluation itself, so it can answer otherwise at another moment or on another roll. */
    val inputs: Set<EvaluationInput> = emptySet(),
    /** Whether it reads what a server last reported, which changes with each report and exists only where stored data does. */
    val reported: Boolean = false,
    /** Whether it answers null where there is no value to read, as what `.orNull` calls does. */
    val orNull: Boolean = false,
    /** Whether it only asks if a server has a value, so a formula that calls it on one does not need that value there. */
    val presence: Boolean = false,
)

/** How a function reads a live value. [all] reads the values of everyone at once: what `.all` after its name calls. */
class LiveRead(
    val all: FormulaFunction? = null,
)

/** What a function takes from the evaluation calling it, beside its arguments. */
enum class EvaluationInput { Time, Random }

/** Passed for a parameter a call left out, so the generated call uses the Kotlin default. */
data object NotProvided

/** The provider codegen emits for one `@TypewriterFormulaProvider` object. */
interface GeneratedFormulaProvider {
    val functions: List<FormulaFunction>
}

/**
 * One call of a formula function. A generated provider converts at its own edge with [intoKotlin] and [fromKotlin];
 * a core function works on evaluation values directly. The interpreter implements it for each call.
 */
interface FormulaCall : EvaluationValues {
    /** The Kotlin value of [value] at the declared [type], with this call's solved type arguments applied. */
    fun intoKotlin(
        value: Any?,
        type: TypeTemplate,
    ): Any?

    /** The evaluation value of a Kotlin [value] at the declared [type]. */
    fun fromKotlin(
        value: Any?,
        type: TypeTemplate,
    ): Any?

    /** [value] as creator text. */
    fun display(value: Any?): String

    /** The one that [ref] means where this call runs. In a use of a reusable book, that is the one of the same use. */
    fun <R : Resource> identityOf(ref: Ref<*, R>): ResourceIdentity<R> = ResourceIdentity(ref.target)

    /** What this engine knows of the live value of [key]. A host without live values fails the call. */
    fun <T : Live> live(key: LiveKey<T>): LiveAnswer<T> = error("Live values are read on an engine.")

    /** Every value of the live type [declaration] there is, each with its keys. A host without live values fails the call. */
    fun <T : Live> liveAll(declaration: String): List<T> = error("Live values are read on an engine.")

    /**
     * What [engine] last reported about [value], which is one of the key type of [about], or null when it never reported or
     * cannot tell which values it has. A host without stored data fails the call.
     */
    fun fact(
        about: ReportedKey,
        value: Any,
        engine: Engine,
    ): ReportedAnswer? = error("What servers report is read where stored data is.")

    /** The time of the evaluation making this call, in whole milliseconds. Fails with [FormulaFailure.NoTime] where there is none. */
    val now: Instant

    /** The random stream of the evaluation making this call. Fails with [FormulaFailure.NoRun] where nothing runs yet. */
    val random: Random

    /** How many steps the evaluation making this call has left; a call outside an evaluation has no bound. */
    val remainingSteps: Int get() = Int.MAX_VALUE
}

/** Why one evaluation failed. The interpreter adds the failures only it can detect. */
sealed interface FormulaFailure {
    /** A provider threw; [message] is what it said. */
    data class ProviderThrew(
        val message: String,
    ) : FormulaFailure

    data object Overflow : FormulaFailure

    data object DivisionByZero : FormulaFailure

    /** A floating point result was infinite or not a number. */
    data object NotFinite : FormulaFailure

    data object RecursionLimit : FormulaFailure

    data object StepLimit : FormulaFailure

    /** The formula reads the clock where nothing runs yet, as while it is written, so it has no answer. Not an error. */
    data object NoTime : FormulaFailure

    /** The formula rolls anew for each event or chain and none runs it yet, as while it is written. Not an error. */
    data object NoRun : FormulaFailure

    /** Definitions that read each other, sorted, so every member of the loop gives the same failure. */
    data class Cycle(
        val through: List<ResourceId>,
    ) : FormulaFailure

    /** A value needed what is not filled in yet at [at], which has its own finding. */
    data class Unfilled(
        val at: ValueLocation,
    ) : FormulaFailure

    /** The key or element at [at] turned out equal to another one of the map or set that holds it. */
    data class Duplicate(
        val at: ValueLocation,
    ) : FormulaFailure

    /** A live value or a server's report the formula relies on does not exist now, for the reason [because] gives. */
    data class NoValue(
        val because: Because,
    ) : FormulaFailure

    /** The formula needs a thing of the variable called [variable] that was dropped, which nothing brings back. */
    data class Dropped(
        val variable: String,
    ) : FormulaFailure {
        override fun toString() = "This $variable was dropped"
    }

    /**
     * Changes ask what an override makes of the variable called [variable], and where their entry ran nobody asked that,
     * since something was stored differently there.
     */
    data class NotTakenAlong(
        val variable: String,
    ) : FormulaFailure {
        override fun toString() = "What overrides make of $variable did not come along with these changes"
    }

    /** A value read from [on] could not be read, which has its own finding there. */
    data class Dependency(
        val on: ResourceId,
    ) : FormulaFailure
}

/** What a provider throws to fail one evaluation with a stated [reason]. */
class FormulaFailureException(
    val reason: FormulaFailure,
) : RuntimeException(reason.toString())

/** The bounds every evaluation runs within, which the standard library respects too. */
object FormulaLimits {
    /** How deep user functions may call each other. */
    const val MAX_DEPTH: Int = 256

    /** How many steps one evaluation may take; a collection a provider builds costs one step per item. */
    const val MAX_STEPS: Int = 1_000_000
}

package com.typewritermc.formula.testing

import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Formula
import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.formula.Var
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType

// The interpreter's code world: Kotlin records with generated bindings, and providers whose generated invocations the
// interpreter runs, so a test sees what a real extension would get.

@TypewriterType(id = "f0000000000000000000000000000001")
data class Gold(
    val amount: Int,
)

@TypewriterType(id = "f0000000000000000000000000000002")
data class Box<T>(
    val x: T,
)

@TypewriterType(id = "f00000000000000000000000000000ff")
data class Prizes(
    val prize: Reward,
    val settings: Settings,
)

/** Its Kotlin default deliberately differs from the checked catalog fallback. */
@TypewriterType(id = "f0000000000000000000000000000003")
data class Reward(
    val gold: Int,
    val chest: Boolean = true,
) {
    init {
        require(gold >= 0) { "A reward cannot take gold." }
    }
}

/** Five defaulted fields, so a constructor may leave out any number of them. */
@TypewriterType(id = "f0000000000000000000000000000004")
data class Settings(
    val first: Int,
    val second: Int = 2,
    val third: Int = 3,
    val fourth: Int = 4,
    val fifth: Int = 5,
)

@TypewriterType(id = "f0000000000000000000000000000005")
enum class Season { SPRING, WINTER }

@JvmInline
@TypewriterType(id = "f0000000000000000000000000000006")
value class Coins(
    val amount: Int,
)

@TypewriterType(id = "f0000000000000000000000000000007")
sealed interface Door {
    data object Open : Door

    data object Closed : Door
}

@TypewriterType(id = "f0000000000000000000000000000008")
sealed interface Payment {
    data class Money(
        val amount: Int,
    ) : Payment

    data object Free : Payment
}

/** A record holding a Var, which a formula reads as its value and a provider gets as a Var.Value. */
@TypewriterType(id = "f0000000000000000000000000000009")
data class Mood(
    val level: Var<Int, DefinitionScope>,
)

/** A record holding references. */
@TypewriterType(id = "f000000000000000000000000000000a")
data class Crew(
    val members: List<Ref<ContentReferences.Source, Smith>>,
)

@TypewriterType(id = "f000000000000000000000000000000b")
data class Measure(
    val ratio: Float,
)

/** A resource with a name, which references point at. */
@TypewriterType(id = "f000000000000000000000000000000c")
data class Smith(
    val name: String,
    val mood: Var<Int, DefinitionScope>,
) : Resource

/** A union whose other case holds a Var. */
@TypewriterType(id = "f000000000000000000000000000000d")
sealed interface Signal {
    data object Quiet : Signal

    data class Tuned(
        val level: Var<Int, DefinitionScope>,
    ) : Signal
}

/** What a formula of a [Chained] reads from where it runs: a number only a reader that runs it can give. */
interface ChainContext {
    val chain: Int
}

/** A resource whose value may be computed from a context its source of records cannot fill. */
@TypewriterType(id = "f000000000000000000000000000000e")
data class Chained(
    val chained: Var<Int, ChainContext>,
) : Resource

@TypewriterType(id = "f000000000000000000000000000000f")
data class Scoring(
    val score: Var<(level: Int) -> Int, DefinitionScope>,
)

@TypewriterType(id = "f0000000000000000000000000000010")
data class RewardStyle(
    val reward: Var<Reward, DefinitionScope>,
)

/** A plain record any part of which a formula may give once a Var holds it. */
@TypewriterType(id = "f0000000000000000000000000000011")
data class Haul(
    val gold: Int,
    val rewards: List<Reward>,
    val tags: Set<Int>,
    val odds: Map<Int, Int>,
)

@TypewriterType(id = "f0000000000000000000000000000012")
data class Loot(
    val loot: Var<Haul, ChainContext>,
) : Resource

/** A resource whose value is a function that may read where it runs, beside what it is called with. */
@TypewriterType(id = "f0000000000000000000000000000013")
data class Judged(
    val judge: Var<(level: Int) -> Int, ChainContext>,
) : Resource

/** A type string templates make, which keeps where each part came from. */
@TypewriterType(id = "f0000000000000000000000000000014")
data class Notice(
    val text: String,
)

@TypewriterType(id = "f0000000000000000000000000000015")
data class NoticePart(
    val text: String,
)

/** Providers the interpreter tests call, each stating what a provider receives or returns. */
@TypewriterFormulaProvider
object EvaluationFormulas {
    @TypewriterFormulaName("get")
    fun <T> Box<T>.content(): T = x

    fun <T> wrap(x: T): Box<T> = Box(x)

    fun explode(): Int = throw IllegalStateException("The provider broke.")

    /** Whether the season is winter; fails unless it got the Kotlin constant. */
    fun Season.isCold(): Boolean = this == Season.WINTER

    /** The id of the resource a Ref names; fails unless it got a Ref. */
    fun Ref<ContentReferences.Source, Smith>.targetId(): String = target.value

    /** Calls [transform] on each reference, failing unless each one is a Ref. */
    fun List<Ref<ContentReferences.Source, Smith>>.eachRef(transform: (Ref<ContentReferences.Source, Smith>) -> String): List<String> =
        map { reference ->
            check(reference is Ref<*, *>) { "Not a Ref: $reference" }
            transform(reference)
        }

    /** The gold of every reward; fails unless each one is a Kotlin Reward. */
    fun List<Reward>.totalGold(): Int = sumOf { it.gold }

    /** The Kotlin class names of the values a generic provider gets. */
    fun <T> List<T>.kinds(): List<String> = map { it?.let { value -> value::class.simpleName }.orEmpty() }

    /** The level a Mood holds; fails unless the Var arrived as a Var.Value. */
    fun Mood.levelOf(): Int = (level as Var.Value).value

    fun reward(gold: Int): Reward = Reward(gold, chest = false)

    /** Twice the gold of [reward]; fails unless it got a Kotlin Reward. */
    fun bonusOf(reward: Reward): Int = reward.gold * 2

    /** Gives back the function it got. */
    fun <T, R> pass(transform: (T) -> R): (T) -> R = transform

    /** Calls [block], swallowing anything it throws. */
    fun swallow(block: () -> Int): Int = runCatching(block).getOrDefault(0)

    /** The name of the thread that calls this. */
    fun threadName(): String = Thread.currentThread().name

    /** Whether [block], which names its thread, runs on the thread that calls it. */
    fun runsHere(block: () -> String): Boolean = block() == Thread.currentThread().name

    /** Calls [block] with zero. */
    fun withZero(block: (Int) -> Int): Int = block(0)

    fun <T> Set<T>.again(): Set<T> {
        check(this is Set<*>) { "Not a Set." }
        return this
    }

    fun free(): Payment = Payment.Free

    /** Half of [ratio]; fails unless it got a Kotlin Float. */
    fun half(ratio: Float): Float = ratio / 2

    fun template(parts: List<NoticePart>): Notice = Notice(parts.joinToString("") { it.text })

    fun String.markup(): NoticePart = NoticePart("<$this>")

    fun String.interpolate(): NoticePart = NoticePart("($this)")

    fun Notice.interpolate(): NoticePart = NoticePart("[$text]")

    /** Every notice after [title], in order. */
    fun board(
        title: String,
        notices: List<Notice>,
    ): String = title + notices.joinToString("") { it.text }

    fun announce(text: String): String = "text $text"

    fun announce(notice: Notice): String = "notice ${notice.text}"

    fun <T> same(value: T): T = value

    fun brokenMood(): Mood = Mood(Var.Computed(Formula("1")))
}

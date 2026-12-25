package fixture

import com.typewritermc.formula.EvaluationRandom
import com.typewritermc.formula.EvaluationTime
import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.types.TypewriterType

class Unmapped

@TypewriterType(id = "0d5f2c0c2b7a4c5f9d1b3f6a8e7c4b21")
data class Rank(val level: Int)

@TypewriterFormulaProvider
object Bad {
    fun two(f: (Int, Int) -> Int): Int = f(1, 2) // error: Name each parameter of a function type with two or more parameters.

    fun Int.plus(other: Int): Int = 0 // error: A member of Int hides plus. Give it another Kotlin name and @TypewriterFormulaName.

    fun many(a: Int = 1, b: Int = 2, c: Int = 3, d: Int = 4, e: Int = 5): Int = 0 // error: A formula provider function can default at most four parameters.

    fun four(f: (a: Int, b: Int, c: Int, d: Int) -> Int): Int = 0 // error: A function parameter can have at most three parameters.

    @TypewriterFormulaName("compareTo")
    fun Rank.compare(other: Rank): Int = level - other.level // error: Rank must be Comparable to itself, since formulas also order lists of it.

    fun Unmapped.x(): Int = 1 // error: Unmapped has no catalog type.

    fun <T : Comparable<Int>> odd(value: T): Int = 1 // error: Comparable has no catalog type.

    suspend fun later(): Int = 1 // error: A formula provider function cannot suspend.

    fun spread(vararg values: Int): Int = 0 // error: A formula provider function cannot take a vararg.

    context(text: String)
    fun scoped(): Int = 0 // error: A formula provider function can only take the FormulaCall as a context parameter.

    fun late(@EvaluationTime at: Long): Long = at // error: An @EvaluationTime parameter must be a kotlin.time.Instant.

    fun loaded(@EvaluationRandom dice: Int): Int = dice // error: An @EvaluationRandom parameter must be a kotlin.random.Random.
}

@TypewriterFormulaProvider
class NotAnObject // error: A formula provider must be an object.

@TypewriterFormulaProvider
private object Hidden // error: A formula provider must be visible.

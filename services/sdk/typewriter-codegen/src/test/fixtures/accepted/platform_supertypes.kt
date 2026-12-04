package fixture

import com.typewritermc.types.TypewriterType

// A platform interface gives a type Kotlin behaviour only: it is no parent in the type graph, and nothing is
// generated for it.
@TypewriterType(id = "a0000000000000000000000000000961")
@JvmInline
value class Rank(
    val value: String,
) : Comparable<Rank> {
    override fun compareTo(other: Rank): Int = value.compareTo(other.value)
}

@TypewriterType(id = "a0000000000000000000000000000962")
data class Score(
    val rank: Rank,
    val points: Int,
) : Comparable<Score>,
    java.io.Serializable {
    override fun compareTo(other: Score): Int = points.compareTo(other.points)
}

fun main() {
    check(RankDefinition.declaration.parents.isEmpty()) { RankDefinition.declaration.parents.toString() }
    check(ScoreDefinition.declaration.parents.isEmpty()) { ScoreDefinition.declaration.parents.toString() }
}

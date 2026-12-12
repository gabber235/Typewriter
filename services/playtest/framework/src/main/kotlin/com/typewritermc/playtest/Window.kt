package com.typewritermc.playtest

import skirout.harness.v1.wire.Perception
import kotlin.time.Duration

/** One check of a window: [player] perceives [fact] in some record after its anchor, or, as a never check, in none. */
internal data class Check(
    val player: GamePlayer,
    val fact: Perceivable,
)

/**
 * The rules of one `eventually` window, fed each checked player's perception records in the order the
 * player's client sent them. A client sends a record whenever what the player perceives changed, and
 * numbers its records with a sequence that only grows. [anchors] holds, per player, the sequence number
 * of the record covering the marker Paper sent it before the latest stimulus: every packet Paper sent
 * before the marker shows in a record up to it, so only records after it count. A record the stimulus
 * caused counts and one from before it never does. The record at the anchor is what stood when the
 * stimulus ran; a fact about a change compares with it.
 *
 * A positive check holds once a record after the anchor shows its fact. A never check fails at the first
 * record after the anchor that shows its fact. Once every positive check held, the window is [Verdict.Held]
 * for the players with never checks: each player's records reach the session over a connection of its
 * own, so a record Paper sent one of them before the positive checks held may still be on its way. The
 * window then needs the [confirm]ed record covering a marker Paper sent each of them after that, and
 * judges their never checks up to it. A window needs a positive check, so a requirement always proves
 * something happened.
 */
internal class Window(
    private val anchors: Map<GamePlayer, Long>,
    declared: WindowChecks,
) {
    init {
        if (declared.checks.isEmpty()) {
            throw RequirementRefused("a window needs a positive check: never checks alone could pass without anything happening")
        }
    }

    private val open = declared.checks.toMutableList()
    private val nevers = declared.nevers.toList()
    private val neverPlayers = nevers.map { it.player }.toSet()
    private val lastSeen = mutableMapOf<GamePlayer, Perception>()
    private val atAnchor = mutableMapOf<GamePlayer, Perception>()
    private val judgedUpTo = mutableMapOf<GamePlayer, Long>()
    private var covers: Map<GamePlayer, Long>? = null
    private var verdict: Verdict = Verdict.Open

    /** What the window decided so far. */
    sealed interface Verdict {
        /** A positive check has not held yet. */
        data object Open : Verdict

        /**
         * Every positive check held; the never checks of [players] are judged until the record covering
         * the marker Paper sent each of them since.
         */
        data class Held(
            val players: Set<GamePlayer>,
        ) : Verdict

        data object Passed : Verdict

        data class Missed(
            val report: String,
        ) : Verdict
    }

    /** The window after [player]'s client sent [perception]. */
    fun perceived(
        player: GamePlayer,
        perception: Perception,
    ): Verdict {
        if (decided) return verdict
        lastSeen[player] = perception
        judgedUpTo[player] = maxOf(judgedUpTo[player] ?: Long.MIN_VALUE, perception.sequence)
        val anchor = anchors[player] ?: return verdict
        if (perception.sequence <= anchor) {
            atAnchor[player] = perception
            return settle()
        }
        val stimulus = Stimulus(anchor, atAnchor[player])
        val cover = covers?.get(player)
        if (cover == null || perception.sequence <= cover) {
            nevers.firstOrNull { it.player == player && it.fact.shownIn(perception, stimulus) }?.let { broken ->
                verdict =
                    Verdict.Missed(
                        "${player.name} saw ${broken.fact.shownAs(perception, stimulus)} after the stimulus; " +
                            "it must never see ${broken.fact.description}.",
                    )
                return verdict
            }
        }
        open.removeAll { it.player == player && it.fact.shownIn(perception, stimulus) }
        return settle()
    }

    /**
     * Paper sent each never player a marker after every positive check held, and its client covered it
     * with its record [covers] names: the window passes once each of those records was judged.
     */
    fun confirm(covers: Map<GamePlayer, Long>): Verdict {
        if (decided) return verdict
        this.covers = covers
        return settle()
    }

    private val decided: Boolean get() = verdict == Verdict.Passed || verdict is Verdict.Missed

    /** The verdict once the latest record was judged: open, held for the never players not covered yet, or passed. */
    private fun settle(): Verdict {
        if (open.isNotEmpty()) return verdict
        val uncovered = neverPlayers.filterTo(mutableSetOf()) { !covered(it) }
        verdict = if (uncovered.isEmpty()) Verdict.Passed else Verdict.Held(uncovered)
        return verdict
    }

    private fun covered(player: GamePlayer): Boolean {
        val cover = covers?.get(player) ?: return false
        return (judgedUpTo[player] ?: return false) >= cover
    }

    /** The failure once [timeout] of wall clock ran out with the window still open or held. */
    fun timedOut(timeout: Duration): Verdict.Missed =
        Verdict.Missed(
            buildString {
                open.forEach { append("${it.player.name} did not see ${it.fact.description} within $timeout.\n") }
                (verdict as? Verdict.Held)?.players?.forEach {
                    append(
                        "${it.name}'s records up to its marker did not arrive within $timeout, " +
                            "so its never checks were not judged to the end.\n",
                    )
                }
                open.map { it.player }.distinct().forEach { player ->
                    val last = lastSeen[player]
                    val texts = last?.texts.orEmpty()
                    val shown = if (texts.isEmpty()) "nothing" else texts.joinToString { "${it.element} \"${it.text}\"" }
                    append("${player.name} last saw $shown.\n")
                    open.filter { it.player == player }.mapNotNull { check -> last?.let(check.fact::observed) }.distinct().forEach {
                        append("${player.name} last saw $it.\n")
                    }
                }
            }.trimEnd(),
        )
}

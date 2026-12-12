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
 * of the last record its client sent before the latest stimulus: only records after it count, so a record
 * the stimulus caused counts and one from before it never does. The record at the anchor is what stood
 * when the stimulus ran; a fact about a change compares with it.
 *
 * A positive check holds once a record after the anchor shows its fact. A never check fails at the first
 * record after the anchor that shows its fact; it is judged only until every positive check held, so it
 * adds no waiting. A window needs a positive check, so a requirement always proves something happened.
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
    private val lastSeen = mutableMapOf<GamePlayer, Perception>()
    private val atAnchor = mutableMapOf<GamePlayer, Perception>()
    private var verdict: Verdict = Verdict.Open

    /** What the window decided so far. */
    sealed interface Verdict {
        data object Open : Verdict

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
        if (verdict != Verdict.Open) return verdict
        lastSeen[player] = perception
        val anchor = anchors[player] ?: return verdict
        if (perception.sequence <= anchor) {
            atAnchor[player] = perception
            return verdict
        }
        val stimulus = Stimulus(anchor, atAnchor[player])
        nevers.firstOrNull { it.player == player && it.fact.shownIn(perception, stimulus) }?.let { broken ->
            verdict =
                Verdict.Missed(
                    "${player.name} saw ${broken.fact.shownAs(perception, stimulus)} after the stimulus; " +
                        "it must never see ${broken.fact.description}.",
                )
            return verdict
        }
        open.removeAll { it.player == player && it.fact.shownIn(perception, stimulus) }
        if (open.isEmpty()) verdict = Verdict.Passed
        return verdict
    }

    /** The failure once [timeout] of wall clock ran out with the window still open. */
    fun timedOut(timeout: Duration): Verdict.Missed =
        Verdict.Missed(
            buildString {
                open.forEach { append("${it.player.name} did not see ${it.fact.description} within $timeout.\n") }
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

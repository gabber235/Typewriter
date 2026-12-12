package com.typewritermc.playtest

import com.typewritermc.playtest.wire.ofRepeat
import skirout.harness.v1.test_run.AttemptPolicy

/**
 * What this test JVM's run asks of its requirements, as the `gameTest` task passes it: how their
 * attempts are made (`playtest.repeat`, read by [ofRepeat]), and which the quarantine holds
 * (`playtest.quarantine`): those run once and never block. Which requirements run is testBalloon's
 * selection.
 */
internal class RunPlan private constructor(
    val policy: AttemptPolicy,
    private val quarantined: Set<String>,
) {
    /** Whether the quarantine holds the requirement [id], whose test is [testId]. */
    fun quarantines(
        id: String,
        testId: String,
    ): Boolean = id in quarantined || testId in quarantined

    companion object {
        /** This test JVM's plan, from its system properties. */
        val current: RunPlan by lazy {
            of(System.getProperties().stringPropertyNames().associateWith { System.getProperty(it) })
        }

        /** The plan [properties] ask for. */
        fun of(properties: Map<String, String>): RunPlan {
            val quarantined =
                properties["playtest.quarantine"]
                    .orEmpty()
                    .split(',')
                    .map(String::trim)
                    .filter(String::isNotEmpty)
                    .toSet()
            return RunPlan(AttemptPolicy.ofRepeat(properties["playtest.repeat"]), quarantined)
        }
    }
}

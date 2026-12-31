package com.typewritermc.testkit

import io.kotest.property.PropTestConfig
import kotlin.random.Random

/** Whether long tests run at full length, as every night and before a release (`-Ptypewriter.cases=full`). */
private val full = System.getProperty("typewriter.cases") == "full"

/** The seed every search of a full run starts from: a new one each time, or the one `-Ptypewriter.seed` repeats. */
@Suppress("ForbiddenMethodCall") // A test process has no logger, and whoever reads a failed night needs the seed.
private val fullSeed: Long by lazy {
    (System.getProperty("typewriter.seed")?.toLong() ?: Random.nextLong()).also {
        println("The searches of this run repeat with -Ptypewriter.cases=full -Ptypewriter.seed=$it")
    }
}

/** [short] in every check, and [full][fullLength] at night, for a test whose length is the point. */
fun <T> cases(
    short: T,
    fullLength: T,
): T = if (full) fullLength else short

/**
 * A search over random cases: [short] of them from the fixed [seed] in every check, so a check always tries the same
 * ones, and [fullLength] from a new seed at night. A case the night finds becomes an example of its own.
 */
fun search(
    seed: Long,
    short: Int,
    fullLength: Int,
): PropTestConfig = if (full) PropTestConfig(seed = fullSeed, iterations = fullLength) else PropTestConfig(seed = seed, iterations = short)

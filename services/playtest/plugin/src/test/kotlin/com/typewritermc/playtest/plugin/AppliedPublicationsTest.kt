package com.typewritermc.playtest.plugin

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly

val AppliedPublicationsTest by testSuite {
    test("a publication the engine applied before the pool connected reaches the pool once it connects") {
        val applied = AppliedPublications { 0 }
        val pool = mutableListOf<String>()

        applied.applied("first")
        applied.applied("second")
        applied.sendTo { pool += it.publication() }

        pool shouldContainExactly listOf("second")
    }

    test("each publication the engine applies once the pool is connected reaches the pool in order") {
        val applied = AppliedPublications { 0 }
        val pool = mutableListOf<String>()

        applied.sendTo { pool += it.publication() }
        pool.shouldBeEmpty()
        applied.applied("first")
        applied.applied("second")

        pool shouldContainExactly listOf("first", "second")
    }

    test("each publication reaches the pool with the last tick that ended before the engine applied it") {
        var ended = 304
        val applied = AppliedPublications { ended }
        val pool = mutableListOf<AppliedPublications.Applied>()

        applied.sendTo(pool::add)
        applied.applied("first")
        ended = 339
        applied.applied("second")

        pool shouldContainExactly listOf(AppliedPublications.Applied("first", 304), AppliedPublications.Applied("second", 339))
    }
}

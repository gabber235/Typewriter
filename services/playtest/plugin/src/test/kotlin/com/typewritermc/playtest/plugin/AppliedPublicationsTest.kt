package com.typewritermc.playtest.plugin

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly

val AppliedPublicationsTest by testSuite {
    test("a publication the engine applied before the pool connected reaches the pool once it connects") {
        val applied = AppliedPublications()
        val pool = mutableListOf<String>()

        applied.applied("first")
        applied.applied("second")
        applied.sendTo(pool::add)

        pool shouldContainExactly listOf("second")
    }

    test("each publication the engine applies once the pool is connected reaches the pool in order") {
        val applied = AppliedPublications()
        val pool = mutableListOf<String>()

        applied.sendTo(pool::add)
        pool.shouldBeEmpty()
        applied.applied("first")
        applied.applied("second")

        pool shouldContainExactly listOf("first", "second")
    }
}

package com.typewritermc.types

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe

val IdentityKeyTest by testSuite {
    test("two links to one resource that differ only in their opposite share one identity") {
        linkTo("reward", "givenBy").identityKey() shouldBe linkTo("reward", null).identityKey()
    }

    test("links to different resources keep different identities") {
        linkTo("reward", "givenBy").identityKey() shouldNotBe linkTo("other", "givenBy").identityKey()
    }

    test("links through different inlets of one use keep different identities") {
        val opening = linkTo("gate_7", null, inlet = "open_it")

        setOf(linkTo("gate_7", null), opening, linkTo("gate_7", null, inlet = "close_it")).map { it.identityKey() }.toSet() shouldHaveSize 3
        opening.identityKey() shouldBe linkTo("gate_7", "givenBy", inlet = "open_it").identityKey()
    }

    test("a set of such links compares by the same identity") {
        setValueOf(linkTo("reward", "first")).identityKey() shouldBe setValueOf(linkTo("reward", "second")).identityKey()
    }
}

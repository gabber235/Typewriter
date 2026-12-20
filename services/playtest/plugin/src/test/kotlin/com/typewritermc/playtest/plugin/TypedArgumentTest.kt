package com.typewritermc.playtest.plugin

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val TypedArgumentTest by testSuite {
    test("a command line names its command and the word the player is typing at its end") {
        "/warp ".typedArgument shouldBe TypedArgument("warp", "")
        "/warp s".typedArgument shouldBe TypedArgument("warp", "s")
        "/warp to sp".typedArgument shouldBe TypedArgument("warp", "sp")
    }

    test("a command named in another case or with the probes' namespace is the same command, as Paper's command map finds it") {
        "/Warp s".typedArgument shouldBe TypedArgument("warp", "s")
        "/playtest:warp sp".typedArgument shouldBe TypedArgument("warp", "sp")
    }

    test("a line still typing the command's name, no command at all, or another plugin's command types no argument of a probe command") {
        "/war".typedArgument shouldBe null
        "warp s".typedArgument shouldBe null
        "/minecraft:warp s".typedArgument shouldBe null
    }
}

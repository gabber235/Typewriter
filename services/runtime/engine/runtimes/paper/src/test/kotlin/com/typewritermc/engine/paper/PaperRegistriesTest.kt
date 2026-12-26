package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.server.GameRuleValue
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe

val PaperRegistriesTest by testSuite {
    test("a statistic is known by the key of the game, and one counted per block has none") {
        statisticKey("minecraft.custom:minecraft.play_time") shouldBe "minecraft:play_time"
        statisticKey("minecraft.mined:minecraft.stone") shouldBe null
    }

    test("a registry the game does not have yet is unknown, and any other mistake in reading it is not hidden") {
        ifReleased { "game_rule" } shouldBe "game_rule"
        ifReleased<String> { throw NoSuchFieldError("GAME_RULE") } shouldBe null
        shouldThrow<NoSuchMethodError> { ifReleased<String> { throw NoSuchMethodError("keyStream") } }
    }

    test("a registry that supports no tags has unknown tags, and one without any is known to have none") {
        ifSupported { emptyList<String>() } shouldBe emptyList()
        ifSupported<List<String>> { throw UnsupportedOperationException("not a real registry") } shouldBe null
    }

    test("a game rule says what it holds, also one of a kind the game does not have yet") {
        ruleValue(Boolean::class.javaObjectType) shouldBe GameRuleValue.TrueOrFalse
        ruleValue(Int::class.javaObjectType) shouldBe GameRuleValue.WholeNumber
        ruleValue(String::class.java) shouldBe GameRuleValue.Other
    }
}

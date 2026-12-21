package com.typewritermc.realm.storage

import com.typewritermc.events.RuleBindings
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleSlot
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlin.reflect.typeOf

val StoredRuleKeySpaceTest by testSuite {
    test("a stored result must distinguish every eligible invocation key") {
        val slots = listOf(RuleSlot("player", typeOf<String>()), RuleSlot("entry", typeOf<Int>()))
        val output = RuleBindings(emptyList()).link(listOf(RuleInput("player", typeOf<String>())), slots)
        shouldThrow<IllegalArgumentException> {
            StoredRuleKeySpace().register("progress", "total", setOf("player", "entry"), output)
        }.message shouldBe "Stored rule progress loses invocation keys: entry"
    }

    test("a stored declaration has one maintained producer declaration") {
        val slots = listOf(RuleSlot("player", typeOf<String>()))
        val output = RuleBindings(emptyList()).link(listOf(RuleInput("owner", typeOf<String>())), slots)
        val keys = StoredRuleKeySpace()
        keys.register("first", "total", setOf("player"), output)
        shouldThrow<IllegalArgumentException> {
            keys.register("second", "total", setOf("player"), output)
        }.message shouldBe "Stored result total has multiple producers: first, second"
    }

    test("renamed result roles retain the selected invocation key") {
        val slots = listOf(RuleSlot("player", typeOf<String>()), RuleSlot("entry", typeOf<Int>()))
        val output =
            RuleBindings(emptyList()).link(listOf(RuleInput("owner", typeOf<String>()), RuleInput("resource", typeOf<Int>())), slots)
        StoredRuleKeySpace().register("progress", "total", setOf("player", "entry"), output)
    }
}

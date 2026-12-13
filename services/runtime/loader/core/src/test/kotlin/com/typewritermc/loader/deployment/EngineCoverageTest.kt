package com.typewritermc.loader.deployment

import com.typewritermc.imprint.EntryTypeId
import com.typewritermc.loader.EnabledPlugin
import com.typewritermc.loader.rollout.testing.FixturePart
import com.typewritermc.loader.rollout.testing.PRIMARY_ENGINE_CAPABILITY
import com.typewritermc.loader.rollout.testing.coverageOf
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val EngineCoverageTest by testSuite {
    val giveMoney = EntryTypeId("fixture:give_money")

    test("an entry type whose handling part needs a plugin no engine reports runs nowhere, saying what it needs") {
        coverageOf(FixturePart("vault", plugins = listOf("Vault"), handles = listOf(giveMoney.canonicalText))) shouldBe
            mapOf(giveMoney to listOf("needs the Vault plugin"))
    }

    test("an entry type whose handling parts all run nowhere names every need") {
        coverageOf(
            FixturePart("vault", plugins = listOf("Vault"), handles = listOf(giveMoney.canonicalText)),
            FixturePart("economy", plugins = listOf("Economy"), handles = listOf(giveMoney.canonicalText)),
        ) shouldBe mapOf(giveMoney to listOf("needs the Vault plugin", "needs the Economy plugin"))
    }

    test("an entry type one of whose handling parts runs on some engine runs") {
        coverageOf(
            FixturePart("vault", plugins = listOf("Vault"), handles = listOf(giveMoney.canonicalText)),
            FixturePart("economy", plugins = listOf("Economy"), handles = listOf(giveMoney.canonicalText)),
            plugins = listOf(EnabledPlugin("Economy", "2.0.0")),
        ) shouldBe emptyMap()
    }

    test("an entry type for an engine kind the Realm has none of needs that kind of engine") {
        coverageOf(FixturePart("folia", engine = "typewritermc:folia", handles = listOf(giveMoney.canonicalText))) shouldBe
            mapOf(giveMoney to listOf("needs a typewritermc:folia engine"))
    }

    test("a part for a capability some engine has needs only what that engine lacks") {
        coverageOf(
            FixturePart(
                "vault",
                capability = PRIMARY_ENGINE_CAPABILITY.value,
                plugins = listOf("Vault"),
                handles = listOf(giveMoney.canonicalText),
            ),
        ) shouldBe mapOf(giveMoney to listOf("needs the Vault plugin"))
    }

    test("an entry type for a capability no engine has needs an engine with it") {
        coverageOf(FixturePart("regions", capability = "fixture:regions", handles = listOf(giveMoney.canonicalText))) shouldBe
            mapOf(giveMoney to listOf("needs an engine with fixture:regions"))
    }

    test("a part that handles no entry type puts nothing in the coverage") {
        coverageOf(FixturePart("vault", plugins = listOf("Vault"))) shouldBe emptyMap()
    }
}

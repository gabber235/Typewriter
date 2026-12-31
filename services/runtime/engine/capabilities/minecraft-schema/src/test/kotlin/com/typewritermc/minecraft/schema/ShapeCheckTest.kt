package com.typewritermc.minecraft.schema

import com.typewritermc.minecraft.schema.PinnedInputs.problemsAfter
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.string.shouldStartWith

private infix fun List<String>.shouldOnlySay(start: String) {
    this shouldHaveSize 1
    single() shouldStartWith start
}

val ShapeCheckTest by testSuite {
    test("the reviewed shapes agree with the pinned schema and registries at every release") {
        problemsAfter { it }.shouldBeEmpty()
    }

    test("a component nobody described is reported") {
        val waxed = "component waxed Waxed >=26.3 \"The block the item places cannot be changed by hand.\" icon=mdi:candle\n"
        problemsAfter { it.replacingOnce(waxed, "") } shouldBe
            listOf("`waxed`: nobody described this component (26.3).")
    }

    test("a component is reported for exactly the releases where its availability is wrong") {
        val problems = problemsAfter { it.replacingOnce("component weapon Weapon >=1.21.5", "component weapon Weapon >=1.21.7") }
        problems.first { "registry" in it } shouldBe "`weapon`: described as absent, but the registry has it (1.21.5 to 1.21.6)."
    }

    test("a missing field and an unknown case are reported with both sides") {
        val field = "  damage_per_block damagePerBlock int[0..] = `1` ~ `int@1..` \"The game also takes 0.\"\n"
        val missing = problemsAfter { it.replacingOnce(field, "") }
        missing shouldHaveSize 2
        missing.forEach {
            it shouldStartWith "`tool`: described as"
            it.substringBefore("but the schema").contains("damage_per_block") shouldBe false
            it.substringAfter("but the schema") shouldContain "damage_per_block?:int@1.."
        }
        missing.map { it.substringAfterLast("(") } shouldBe listOf("1.21.4).", "1.21.5 to 26.3).")
        problemsAfter { it.replacingOnce("ClearAllEffects clear_all_effects", "ClearAllEffects clear_effects") } shouldBe
            listOf(
                "`ConsumeEffect clear_all_effects`: described as `none`, but the schema says `{}` (1.21.4 to 26.3).",
                "`ConsumeEffect clear_effects`: described as `{}`, but the schema says `none` (1.21.4 to 26.3).",
            )
    }

    test("a value the schema adds to a choice is reported") {
        val problems = problemsAfter { it.replacingOnce("  none whack stab", "  none whack") }
        problems shouldOnlySay "`SwingKind`: described as `enum(none,whack)`, but the schema says `enum(none,whack,stab)`"
    }

    test("a deviation the schema no longer needs is reported, so none outlives its reason") {
        problemsAfter { it.replacingOnce("damagePerBlock int[0..]", "damagePerBlock int[1..]") } shouldBe
            listOf("`tool`: the deviation `int@1..` says what the shape says already.")
    }

    test("a release the shapes do not cover is reported") {
        problemsAfter { it.replacingOnce(" 26.2 26.3\n", " 26.2\n") }.first() shouldContain "The shapes cover"
    }

    test("a shape nothing uses is reported") {
        val extra = "record Unused java::util::avatar::ProfileProperty2 \"Nothing.\"\n  name name text\n\ncomponent max_stack_size"
        problemsAfter { it.replacingOnce("component max_stack_size", extra) } shouldBe
            listOf("`Unused`: the schema has no `java::util::avatar::ProfileProperty2`.", "`Unused`: no component uses this.")
    }
}

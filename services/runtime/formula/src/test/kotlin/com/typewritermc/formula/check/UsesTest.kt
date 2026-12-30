package com.typewritermc.formula.check

import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.WorldResource
import com.typewritermc.formula.testing.boolean
import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.checkerResources
import com.typewritermc.formula.testing.door
import com.typewritermc.formula.testing.function
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.listType
import com.typewritermc.formula.testing.nullable
import com.typewritermc.formula.testing.player
import com.typewritermc.formula.testing.problem
import com.typewritermc.formula.testing.shouldAnswer
import com.typewritermc.formula.testing.type
import com.typewritermc.types.ResourceId
import com.typewritermc.types.function
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.TypeUse

/** A reusable book, `Gate`, of which each use is a door here: what it shows is read in one use of it. */
val UsesTest by testSuite {
    val shown =
        listOf(
            WorldResource("open", boolean, keys = emptyMap()),
            WorldResource("visits", int, keys = mapOf("protagonist" to player)),
            WorldResource("width", int),
            WorldResource("isNear", function("distance" to int, result = boolean)),
        )
    val world =
        CheckerWorld(
            checkerResources + listOf(WorldResource("north_gate", door), WorldResource("nearest", nullable(door))),
            reused = mapOf(WorldResource("Gate", door) to shown),
        )

    fun reading(
        source: String,
        result: TypeUse,
    ) = check(source, function(context = listOf("protagonist" to player, "alice" to player), result = result), world)

    test("what a book shows is read in one use of it, with its keys as anywhere else") {
        reading("north_gate.open", boolean) shouldAnswer type(boolean)
        reading("north_gate.width + 1", int) shouldAnswer type(int)
        reading("north_gate.isNear(5)", boolean) shouldAnswer type(boolean)
        reading("nearest?.open ?: false", boolean) shouldAnswer type(boolean)
        for (source in listOf("north_gate.visits", "north_gate.visits(alice)")) {
            val read = reading(source, int)
            read shouldAnswer type(int)
            (read.tree as ResourceRead).use shouldBe ResourceRead(ResourceId("north_gate"), door, com.typewritermc.formula.TextSpan(0, 10))
        }
    }

    test("a use that may be missing is read behind a question mark, and what a book does not have is unknown") {
        reading("nearest.open", boolean) shouldAnswer problem("formula_nullable_read")
        reading("north_gate.secret", boolean) shouldAnswer problem("formula_unknown_member", at = 11..17)
    }

    test("the name of a book is the type of its uses, and lists all of them") {
        reading("Gate.all", listType(door)) shouldAnswer type(listType(door))
        reading("Gate.all.count { it.open }", int) shouldAnswer type(int)
        reading("let of(it: Gate): Int = it.width\nof(north_gate)", int) shouldAnswer type(int)
        reading("Gate", door) shouldAnswer problem("formula_book_alone", at = 0..4)
    }

    test("a name of a reusable book cannot be read from outside without a use") {
        val open = StoredFormula("open", listOf(StoredReference(com.typewritermc.formula.TextSpan(0, 4), ResourceId("open"))))
        with(world) { open.check(function(result = boolean).function!!) } shouldAnswer problem("formula_needs_use")
    }
}

package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.MAX_NBT_DEPTH
import com.typewritermc.engine.minecraft.item.Nbt
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe

val SnbtReaderTest by testSuite {
    test("data keeps the width of every number, the kind of every array and any text") {
        val text =
            """{a:1b,"b c":-2s, d:3,e:4L,f:0.5f,g:1.0E10d,h:[B;1b,-1b],i:[I;5],j:[L;],k:['it"s',"it's \"\\\n"],l:{},m:[]}"""
        parseSnbt(text) shouldBe
            record(
                "a" to Nbt.ByteValue(1),
                "b c" to Nbt.ShortValue(-2),
                "d" to Nbt.IntValue(3),
                "e" to Nbt.LongValue(4),
                "f" to Nbt.FloatValue(0.5f),
                "g" to Nbt.DoubleValue(1.0E10),
                "h" to Nbt.Bytes(listOf(1, -1)),
                "i" to Nbt.Ints(listOf(5)),
                "j" to Nbt.Longs(emptyList()),
                "k" to list(Nbt.Text("it\"s"), Nbt.Text("it's \"\\\n")),
                "l" to record(),
                "m" to list(),
            )
    }

    test("a control character comes back from the way the game escapes it") {
        parseSnbt(""""\x07\t\s"""") shouldBe Nbt.Text("\u0007\t ")
    }

    test("broken data is refused at the place it goes wrong") {
        val places = mapOf("" to 1, "{a:1" to 5, "{a 1}" to 4, "[1 2]" to 4, "{} x" to 4, "\"open" to 6, "[X;1]" to 6, "\"\\q\"" to 4)
        for ((text, place) in places) {
            withClue(text) {
                shouldThrow<Unfaithful> { parseSnbt(text) }.problems.single().reason shouldBe
                    "This data breaks off or goes wrong at character $place."
            }
        }
    }

    test("a word that is no number is refused instead of read as text") {
        shouldThrow<Unfaithful> { parseSnbt("{a:ferry}") }.problems.single().reason shouldBe
            "This data has `ferry` where a number or a text in quotes belongs."
    }

    test("data nested without end is refused before it can fill the stack") {
        shouldThrow<Unfaithful> { parseSnbt("[".repeat(100_000)) }.problems.single().reason shouldBe
            "This data nests more than $MAX_NBT_DEPTH deep."
    }
}

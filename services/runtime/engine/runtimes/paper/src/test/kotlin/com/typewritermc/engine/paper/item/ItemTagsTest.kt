package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.ItemMismatch
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.text.RichText
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.util.zip.GZIPOutputStream

/** The bytes of a saved compound whose tags [write] writes, as the game's data format lays them out. */
private fun saved(write: DataOutputStream.() -> Unit): ByteArray {
    val bytes = ByteArrayOutputStream()
    DataOutputStream(GZIPOutputStream(bytes)).use { output ->
        output.writeByte(COMPOUND)
        output.writeUTF("")
        output.write()
        output.writeByte(END)
    }
    return bytes.toByteArray()
}

private fun DataOutputStream.field(
    kind: Int,
    name: String,
) {
    writeByte(kind)
    writeUTF(name)
}

val ItemTagsTest by testSuite {
    test("saved bytes keep the width of every number, the kind of every array and any text") {
        val bytes =
            saved {
                field(BYTE, "byte")
                writeByte(1)
                field(SHORT, "short")
                writeShort(2)
                field(LONG, "long")
                writeLong(3)
                field(DOUBLE, "double")
                writeDouble(0.1)
                field(INTS, "ints")
                writeInt(1)
                writeInt(4)
                field(TEXT, "text")
                writeUTF("a\u0000é😀")
            }
        SavedNbt(GameVersion(26, 3)).read(bytes) shouldBe
            record(
                "byte" to Nbt.ByteValue(1),
                "short" to Nbt.ShortValue(2),
                "long" to Nbt.LongValue(3),
                "double" to Nbt.DoubleValue(0.1),
                "ints" to Nbt.Ints(listOf(4)),
                "text" to Nbt.Text("a\u0000é😀"),
            )
    }

    test("a list of mixed tags is unwrapped only on a release that wraps them") {
        val bytes =
            saved {
                field(LIST, "list")
                writeByte(COMPOUND)
                writeInt(1)
                field(BYTE, "")
                writeByte(1)
                writeByte(END)
            }
        SavedNbt(GameVersion(1, 21, 5)).read(bytes) shouldBe record("list" to list(Nbt.ByteValue(1)))
        SavedNbt(GameVersion(1, 21, 4)).read(bytes) shouldBe record("list" to list(record("" to Nbt.ByteValue(1))))
    }

    test("a number a tag cannot hold is refused where it is") {
        val bytes =
            saved {
                field(COMPOUND, "minecraft:custom_data")
                field(DOUBLE, "speed")
                writeDouble(Double.NaN)
                writeByte(END)
            }
        shouldThrow<Unfaithful> { SavedNbt(GameVersion(26, 3)).read(bytes) }.problems shouldBe
            listOf(ItemMismatch(listOf("minecraft:custom_data", "speed"), "A number in a tag must be finite."))
    }

    test("a stack nested deeper than any item needs is refused, and one just within that is read") {
        // Lists inside each other, with the innermost one that many levels below the stack itself.
        fun nested(levels: Int) =
            saved {
                field(LIST, "deep")
                repeat(levels - 1) {
                    writeByte(LIST)
                    writeInt(1)
                }
                writeByte(END)
                writeInt(0)
            }

        val nbt = SavedNbt(GameVersion(26, 3))
        nbt.read(nested(MAX_SAVED_DEPTH - 1)).values.keys shouldBe setOf("deep")
        for (levels in listOf(MAX_SAVED_DEPTH, 100_000)) {
            shouldThrow<Unfaithful> { nbt.read(nested(levels)) }.problems shouldBe
                refused("This item nests its data more than $MAX_SAVED_DEPTH deep.")
        }
    }

    test("a length past what a stack may hold is refused before any of it is read") {
        val nbt = SavedNbt(GameVersion(26, 3))
        // Nothing follows the length, so reading on would end the data instead.
        for (kind in listOf(INTS, BYTES, LONGS)) {
            withClue(kind) {
                val bytes =
                    saved {
                        field(kind, "huge")
                        writeInt(Int.MAX_VALUE)
                    }
                shouldThrow<Unfaithful> { nbt.read(bytes) }.problems shouldBe TOO_MANY
            }
        }
        val list =
            saved {
                field(LIST, "huge")
                writeByte(COMPOUND)
                writeInt(Int.MAX_VALUE)
            }
        shouldThrow<Unfaithful> { nbt.read(list) }.problems shouldBe TOO_MANY
        val negative =
            saved {
                field(INTS, "broken")
                writeInt(-1)
            }
        shouldThrow<Unfaithful> { nbt.read(negative) }.problems shouldBe refused("The saved data of this item is broken.")
    }

    test("values and bytes count over the whole stack, not for each tag") {
        val nbt = SavedNbt(GameVersion(26, 3))
        val half = MAX_SAVED_VALUES / 2
        val values =
            saved {
                for (name in listOf("a", "b")) {
                    field(BYTES, name)
                    writeInt(half)
                    write(ByteArray(half))
                }
            }
        shouldThrow<Unfaithful> { nbt.read(values) }.problems shouldBe TOO_MANY

        val text = "x".repeat(65_535)
        val bytes =
            saved {
                repeat(MAX_SAVED_BYTES / text.length + 1) {
                    field(TEXT, "text $it")
                    writeUTF(text)
                }
            }
        shouldThrow<Unfaithful> { nbt.read(bytes) }.problems shouldBe refused("This item holds more than $MAX_SAVED_BYTES bytes of data.")
    }

    test("the JSON of an older text is refused when it nests too deep, whatever its strings hold") {
        val texts = TextTags(OLD_SERVER.version, OLD_SERVER.dataVersion)
        for (json in listOf("[".repeat(30_000), "['\"'," + "[".repeat(30_000))) {
            shouldThrow<Unfaithful> { texts.read(Nbt.Text(json)) }.problems shouldBe refused("This text is nested too deep.")
        }
        shouldThrow<Unfaithful> { texts.read(Nbt.Text("{")) }.problems shouldBe refused("This is not text the game can show.")
        val brackets = RichText("[".repeat(MAX_SAVED_DEPTH + 1))
        texts.read(texts.write(brackets)) shouldBe brackets
    }

    test("a command names the item, its components, its removals and the width of every number") {
        val data =
            record(
                "b" to Nbt.ByteValue(-1),
                "s" to Nbt.ShortValue(2),
                "f" to Nbt.FloatValue(0.5f),
                "d" to Nbt.DoubleValue(1.0),
                "longs" to Nbt.Longs(listOf(1, 2)),
                "it's \"a\"" to list(Nbt.Text("\\"), Nbt.LongValue(3)),
            )
        stack("stone", "custom_data" to data, "!rarity" to record()).toCommand() shouldBe
            """minecraft:stone[minecraft:custom_data={"b":-1b,"s":2s,"f":0.5f,"d":1.0d,"longs":[L;1L,2L],""" +
            """"it's \"a\"":["\\",3L]},!minecraft:rarity]"""
    }

    test("a text comes back from the tags or the JSON its release saves") {
        for (server in listOf(OLD_SERVER, NEW_SERVER)) {
            val texts = TextTags(server.version, server.dataVersion)
            for (text in listOf(
                "<red>Ticket <bold>5",
                "<click:run_command:/warp dock>go",
                "<hover:show_text:'<gold>tip'>x",
                "<lang:ferry.fare:'<5>'>",
                "<!italic>plain",
            )) {
                withClue("$text on ${server.version}") {
                    val tag = texts.write(RichText(text))
                    texts.write(texts.read(tag)) shouldBe tag
                }
            }
        }
    }

    test("a text with something Adventure would drop is refused by name") {
        val texts = TextTags(NEW_SERVER.version, NEW_SERVER.dataVersion)
        val held = record("minecraft:damage" to Nbt.IntValue(1))
        val item = record("action" to Nbt.Text("show_item"), "id" to Nbt.Text("minecraft:stone"), "components" to held)
        val dialog = record("action" to Nbt.Text("show_dialog"), "dialog" to Nbt.Text("ferry:fares"))
        for ((field, reason) in listOf(
            ("hover_event" to item) to "Typewriter cannot keep `components` of a text.",
            ("click_event" to dialog) to "Typewriter cannot keep the click `show_dialog`.",
            ("wobble" to Nbt.ByteValue(1)) to "Typewriter cannot keep `wobble` of a text.",
        )) {
            shouldThrow<Unfaithful> { texts.read(record("text" to Nbt.Text("x"), field)) }.problems shouldBe
                listOf(ItemMismatch(emptyList(), reason))
        }
    }
}

private fun refused(reason: String) = listOf(ItemMismatch(emptyList(), reason))

private val TOO_MANY = refused("This item holds more than $MAX_SAVED_VALUES values.")

private const val END = 0
private const val BYTE = 1
private const val SHORT = 2
private const val LONG = 4
private const val DOUBLE = 6
private const val BYTES = 7
private const val TEXT = 8
private const val LIST = 9
private const val COMPOUND = 10
private const val INTS = 11
private const val LONGS = 12

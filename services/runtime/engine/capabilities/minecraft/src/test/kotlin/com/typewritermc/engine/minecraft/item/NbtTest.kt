package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.item.ItemFormulas.compound
import com.typewritermc.engine.minecraft.item.ItemFormulas.text
import com.typewritermc.engine.minecraft.item.ItemFormulas.wholeNumber
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe

val NbtTest by testSuite {
    test("the same number in another width is another tag") {
        val one: Nbt = Nbt.ByteValue(1)
        one shouldNotBe Nbt.IntValue(1)
        (Nbt.Ints(listOf(1)) as Nbt) shouldNotBe Nbt.Items(listOf(Nbt.IntValue(1)))
    }

    test("a plugin's marker reads through its group, and a value of another kind reads as nothing") {
        val data = Nbt.Compound(mapOf("PublicBukkitValues" to Nbt.Compound(mapOf("ferry:level" to Nbt.ByteValue(2)))))
        val plugin = data.compound("PublicBukkitValues")
        plugin?.wholeNumber("ferry:level") shouldBe 2L
        plugin?.text("ferry:level") shouldBe null
        data.compound("missing") shouldBe null
    }

    test("custom data is refused past its depth") {
        fun deep(levels: Int): Nbt.Compound =
            (1 until levels).fold(Nbt.Compound(emptyMap())) { inner, _ -> Nbt.Compound(mapOf("in" to inner)) }
        CustomData(deep(MAX_NBT_DEPTH)).tags.values.size shouldBe 1
        shouldThrow<IllegalArgumentException> { CustomData(deep(MAX_NBT_DEPTH + 1)) }.message shouldBe
            "Custom data can nest at most $MAX_NBT_DEPTH deep."
    }

    test("custom data is refused past its size, and array elements count") {
        fun ints(count: Int) = CustomData(Nbt.Compound(mapOf("ints" to Nbt.Ints(List(count) { it }))))
        // The root compound and the array itself are the other two.
        ints(MAX_NBT_SIZE - 2).tags.values.size shouldBe 1
        shouldThrow<IllegalArgumentException> { ints(MAX_NBT_SIZE - 1) }.message shouldBe
            "Custom data can hold at most $MAX_NBT_SIZE values."
    }

    test("text longer than a tag can store is refused, counted in the bytes Minecraft writes") {
        Nbt.Text("a".repeat(65_535)).value.length shouldBe 65_535
        shouldThrow<IllegalArgumentException> { Nbt.Text("a".repeat(65_536)) }
        shouldThrow<IllegalArgumentException> { Nbt.Text("€".repeat(21_846)) }
        shouldThrow<IllegalArgumentException> { Nbt.Compound(mapOf("a".repeat(65_536) to Nbt.ByteValue(1))) }
    }

    test("a number that is not finite cannot be saved") {
        shouldThrow<IllegalArgumentException> { Nbt.DoubleValue(Double.NaN) }
        shouldThrow<IllegalArgumentException> { Nbt.FloatValue(Float.POSITIVE_INFINITY) }
    }
}

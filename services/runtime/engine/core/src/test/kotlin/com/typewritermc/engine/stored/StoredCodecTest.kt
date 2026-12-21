package com.typewritermc.engine.stored

import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteEvaluation
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue

val StoredCodecTest by testSuite {
    test("a generated write crosses the wire and runs with the original identity") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val player = protagonist("alex")
        val write = SelectPlaytestContent(player, "story")
        val encoded = codec.encode(write)
        codec.identities(encoded) shouldBe setOf(codec.encode(player))
        val decoded = codec.write(DataValue.serializer.fromJsonCode(DataValue.serializer.toJsonCode(encoded)))
        decoded shouldBe write
        val ledger = WriteEvaluation(emptyMap())
        ledger.evaluate(decoded).refusal shouldBe null
        val selected = playtestContent(player)
        val row = ledger.read(selected)!!
        row shouldBe PlaytestContent(player, "story")
        codec.record(codec.encode(row)) shouldBe row
        codec.identity(codec.encode(player)) shouldBe player
    }
}

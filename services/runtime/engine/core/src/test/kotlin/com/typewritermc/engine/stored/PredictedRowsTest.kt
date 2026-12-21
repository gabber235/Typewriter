package com.typewritermc.engine.stored

import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.stored.StoredCodec
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import okio.ByteString.Companion.toByteString
import skirout.editor.v1.stored.StoredSubmission
import java.nio.file.Files

val PredictedRowsTest by testSuite {
    test("an outage allows local admission only for previously loaded queries and current owner tokens") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val player = protagonist("player")
        val owner = codec.encode(player)
        val place = codec.wire(playtestContent(player).place)
        val wanted = StoredDemand(setOf(place), setOf(owner))
        val warm = StoredView(emptyMap(), mapOf(owner to "known"), 0L, true, wanted)
        warm.canPredict(wanted) shouldBe true
        warm.copy(demand = StoredDemand()).canPredict(wanted) shouldBe false
        warm.copy(lifetimes = emptyMap()).canPredict(wanted) shouldBe false
        warm.copy(pending = setOf(place)).canPredict(wanted) shouldBe false
        warm.copy(ready = false).canPredict(wanted) shouldBe false
    }

    test("a reset drops old predicted operations even before the old decision arrives") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val player = protagonist("player")
        val owner = codec.encode(player)
        val place = codec.wire(playtestContent(player).place)
        val old = StoredView(emptyMap(), mapOf(owner to "old"), 0L, true)
        val write = SelectPlaytestContent(player, "attempt")
        val captured = codec.capture(write, old)
        val submission = StoredSubmission.serializer.fromBytes(captured.payload.toByteString())
        submission.lifetimes.single().owner shouldBe owner
        val directory = Files.createTempDirectory("prediction")
        DurableOutbox(directory.resolve("queue"), 4).use { outbox ->
            outbox.admit(captured.payload)
            codec.predicted(old, outbox.predictions())[place] shouldBe codec.encode(PlaytestContent(player, "attempt"))
            codec.predicted(old.copy(pending = setOf(place)), outbox.predictions()) shouldBe emptyMap()
            val fresh = old.copy(lifetimes = mapOf(owner to "new"))
            codec.predicted(fresh, outbox.predictions()) shouldBe emptyMap()
        }
    }
}

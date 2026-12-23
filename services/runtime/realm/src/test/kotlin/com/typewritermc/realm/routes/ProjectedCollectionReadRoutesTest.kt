package com.typewritermc.realm.routes

import com.typewritermc.realm.collection.Thing
import com.typewritermc.realm.collection.isAfter
import com.typewritermc.realm.collection.records
import com.typewritermc.realm.collection.rowField
import com.typewritermc.types.integer
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.collection.ReadCollectionResponse
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId

val ProjectedCollectionReadRoutesTest by testSuite {
    test("the best match comes first however many rows are before it, and only rows a creator can choose are counted") {
        val pack = (0 until 130).associate { "a-%03d".format(it) to Thing("Pack of wolves $it", 1) }
        val others = mapOf("b-hidden" to Thing("Wolf", 0), "z-exact" to Thing("Wolf", 2), "c-goblin" to Thing("Goblin", 1))
        withCollectionReads(projectedCatalog, (pack + others).records()) { wire ->
            val first = wire.read(readRequest(search = "wol", source = projected(), limit = 100)).found
            first.first.first() shouldBe "z-exact"
            first.second shouldBe 131

            val rest = wire.read(readRequest(search = "wol", source = projected(), from = 100, limit = 100)).found
            (first.first + rest.first).toSet() shouldBe pack.keys + "z-exact"
        }
    }

    test("a filter reads what its caller holds and what the resources hold, unsaved edits included, before the range") {
        val saved = mapOf("subject" to Thing("Subject", 1), "low" to Thing("Low", 1), "mid" to Thing("Mid", 2), "top" to Thing("Top", 3))
        withCollectionReads(projectedCatalog, saved.records()) { wire ->
            val above = projected("things", aboveSubject, SUBJECT to stored("subject"))
            wire.read(readRequest(source = above, limit = 1)).found shouldBe (listOf("mid") to 2)
            wire
                .read(readRequest(source = above, edited = mapOf("subject" to Thing("Subject", 2), "low" to Thing("Low", 9)).records()))
                .found shouldBe (listOf("low", "top") to 2)

            wire.read(readRequest(source = projected("things", afterTyped, TYPED to holding("Mid")))).found shouldBe
                (listOf("subject", "top") to 2)
            wire.read(readRequest(search = "top", source = projected("things", afterTyped, TYPED to holding("Mid")))).found shouldBe
                (listOf("top") to 1)
        }
    }

    test("an input that holds nothing keeps no row") {
        withCollectionReads(projectedCatalog, mapOf("thing" to Thing("Thing", 1)).records()) { wire ->
            wire.read(readRequest(source = projected("things", aboveSubject, SUBJECT to stored("gone")))).found shouldBe
                (emptyList<String>() to 0)
        }
    }

    test("a row names the key its collection declares and the resource behind it") {
        withCollectionReads(projectedCatalog, mapOf("2" to Thing("Alpha", 1), "1" to Thing("Beta", 1)).records()) { wire ->
            wire
                .read(readRequest(source = projected("names")))
                .shouldBeInstanceOf<ReadCollectionResponse.RowsWrapper>()
                .value.rows
                .map { it.key to it.resource } shouldBe
                listOf(
                    DataValue.StringValueWrapper("Alpha") to ResourceId(value = "2"),
                    DataValue.StringValueWrapper("Beta") to ResourceId(value = "1"),
                )
        }
    }

    test("a filter the presentation does not publish, or that is sent other inputs than it reads, is refused with the reason") {
        withCollectionReads(projectedCatalog, mapOf("thing" to Thing("Thing", 1)).records()) { wire ->
            val typed = TYPED to holding("a")
            val unpublished = isAfter(rowField("count"), DataValue.integer(-1))
            val refused =
                mapOf(
                    projected("things", unpublished) to "publishes no such filter for things",
                    projected("names", afterTyped, typed) to "publishes no such filter for names",
                    projected("others") to "publishes no collection others",
                    projected("things", formatted) to "runs in the panel only",
                    projected("things", afterTyped) to "reads typed, but was sent no inputs",
                    projected("things", afterTyped, typed, typed) to "reads typed, but was sent typed, typed",
                    projected("things", afterTyped, typed, SUBJECT to stored("thing")) to "was sent typed, subject",
                ) +
                    rowBindings.associate { trusted ->
                        projected("things", afterTyped, typed, trusted to holding("z")) to "was sent typed, ${trusted.value}"
                    }
            refused.forEach { (source, reason) ->
                withClue(source) {
                    wire
                        .read(readRequest(source = source))
                        .shouldBeInstanceOf<ReadCollectionResponse.InvalidErrorWrapper>()
                        .value.diagnostics
                        .single()
                        .message shouldContain reason
                }
            }
        }
    }
}

package com.typewritermc.realm.routes

import com.typewritermc.realm.edit.MANY_FIRST
import com.typewritermc.realm.edit.at
import com.typewritermc.realm.edit.holder
import com.typewritermc.realm.edit.linkItems
import com.typewritermc.realm.edit.node
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.collection.ReadCollectionResponse
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.kernel.v1.resource_id.ResourceId

val LinkTargetReadRoutesTest by testSuite {
    val root = ResourceId(value = "root")
    val middle = ResourceId(value = "middle")
    val leaf = ResourceId(value = "leaf")
    val other = ResourceId(value = "other")

    fun linksTo(
        vararg targets: ResourceId,
        label: String = "",
    ): AuthoringRecord = node(manyFirst = linkItems(MANY_FIRST, *targets), label = label)

    val chain = mapOf(root to linksTo(middle), middle to linksTo(leaf), leaf to node(), other to node())

    test("only what the slot accepts is found and counted, however many other resources come first") {
        val crowd = (0 until 30).associate { ResourceId(value = "a-%02d".format(it)) to node() }
        val holders = mapOf(ResourceId(value = "keeper-1") to holder(), ResourceId(value = "keeper-2") to holder())
        withCollectionReads(linkTargetCatalog, crowd + holders) { wire ->
            val keeper = at(crowd.keys.first(), "keeper")

            wire.read(readRequest(source = linkTargets(keeper), limit = 1)).found shouldBe (listOf("keeper-1") to 2)
            wire.read(readRequest(source = linkTargets(keeper), from = 1, limit = 1)).found shouldBe (listOf("keeper-2") to 2)
        }
    }

    test("a link of an acyclic relation is not offered what would close a cycle, from either end") {
        withCollectionReads(linkTargetCatalog, chain) { wire ->
            wire.read(readRequest(source = linkTargets(newItem(middle, "manyFirst")))).found shouldBe (listOf("leaf", "other") to 2)
            wire.read(readRequest(source = linkTargets(newItem(middle, "manySecond")))).found shouldBe (listOf("other", "root") to 2)
        }
    }

    test("unsaved edits decide what would close a cycle before the range is taken") {
        withCollectionReads(linkTargetCatalog, chain) { wire ->
            val edited = mapOf(root to node(), other to linksTo(middle))

            wire
                .read(readRequest(source = linkTargets(newItem(middle, "manyFirst")), edited = edited, limit = 1))
                .found shouldBe (listOf("leaf") to 2)
            wire
                .read(readRequest(source = linkTargets(newItem(middle, "manyFirst")), edited = edited, from = 1))
                .found shouldBe (listOf("root") to 2)
        }
    }

    test("a link of any other relation can select its own resource") {
        withCollectionReads(linkTargetCatalog, chain) { wire ->
            wire.read(readRequest(source = linkTargets(at(root, "first")))).found shouldBe
                (listOf("leaf", "middle", "other", "root") to 4)
        }
    }

    test("a published collection keeps what it lets a creator choose, unsaved edits included") {
        val labelled = mapOf("a" to "shut", "b" to "open", "c" to "open", "d" to "open").nodes()
        withCollectionReads(linkTargetCatalog, labelled + (ResourceId(value = "holder") to holder())) { wire ->
            val offered = linkTargets(newItem(ResourceId(value = "d"), "manyFirst"), nodeCollection(PresentationRole.INSPECTOR))

            wire.read(readRequest(source = offered, limit = 1)).found shouldBe (listOf("b") to 2)
            wire
                .read(readRequest(source = offered, edited = mapOf("a" to "open", "b" to "shut").nodes()))
                .found shouldBe (listOf("a", "c") to 2)
        }
    }

    test("a collection is the one its own presentation publishes, though another shares its name") {
        withCollectionReads(linkTargetCatalog, mapOf("a" to "shut", "b" to "open").nodes()) { wire ->
            val link = at(ResourceId(value = "a"), "first")

            wire.read(readRequest(source = linkTargets(link, nodeCollection(PresentationRole.INSPECTOR)))).found shouldBe
                (listOf("b") to 1)
            wire.read(readRequest(source = linkTargets(link, nodeCollection(PresentationRole.ITEM)))).found shouldBe
                (listOf("a") to 1)
        }
    }

    test("a search keeps the best matches first, with a collection and without one") {
        val labelled = mapOf("a" to "reopen", "b" to "open", "c" to "shut").nodes()
        withCollectionReads(linkTargetCatalog, labelled) { wire ->
            val link = at(ResourceId(value = "c"), "first")

            wire.read(readRequest(search = "open", source = linkTargets(link))).found shouldBe (listOf("b", "a") to 2)
            wire
                .read(readRequest(search = "open", source = linkTargets(link, nodeCollection(PresentationRole.INSPECTOR))))
                .found shouldBe (listOf("b") to 1)
        }
    }

    test("asking for one target tells whether it can still be chosen") {
        withCollectionReads(linkTargetCatalog, chain) { wire ->
            val link = linkTargets(newItem(middle, "manyFirst"))
            val asked = listOf(other)
            val closing = mapOf(other to linksTo(middle))

            wire.read(readRequest(source = link, among = asked)).found shouldBe (listOf("other") to 1)
            wire.read(readRequest(source = link, among = asked, edited = closing)).found shouldBe (emptyList<String>() to 0)
            wire.read(readRequest(source = link, among = asked, removed = setOf(other))).found shouldBe (emptyList<String>() to 0)
        }
    }

    test("a link or collection the Realm does not know is refused with the reason") {
        withCollectionReads(linkTargetCatalog, chain) { wire ->
            val link = at(root, "first")
            val refused =
                mapOf(
                    linkTargets(at(root, "label")) to "no link",
                    linkTargets(at(ResourceId(value = "gone"), "first")) to "no link",
                    linkTargets(link, nodeCollection(PresentationRole.INSPECTOR, sourceId = "others")) to "publishes no collection others",
                    linkTargets(link, nodeCollection(PresentationRole.WORKSPACE)) to "publishes no collection targets",
                )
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

/** One node per entry, with the entry's value as its label. */
private fun Map<String, String>.nodes(): Map<ResourceId, AuthoringRecord> =
    entries.associate { (id, label) -> ResourceId(value = id) to node(label = label) }

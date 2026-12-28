package com.typewritermc.realm.edit

import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.extensions.basic.entries.sequence.actions.RandomGateEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.SimpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.WeightedLink
import com.typewritermc.extensions.basic.entries.sequence.actions.inputs
import com.typewritermc.extensions.basic.entries.sequence.actions.links
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.randomGateEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.refused
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.formula.EntryInput
import com.typewritermc.formula.Formula
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.Var
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.operations.Unlink
import com.typewritermc.operations.UnlinkInput
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.routes.link
import com.typewritermc.realm.routes.resource
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.delete
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.itemIds
import com.typewritermc.realm.testing.linkAt
import com.typewritermc.realm.testing.references
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.SetupList
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningDefinition
import com.typewritermc.testkit.setup.SetupRejected
import com.typewritermc.types.Ref
import com.typewritermc.types.Type
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** The links between the entries of a chain, as the realm keeps them while a creator edits. */
val ChainLinksTest by testSuite {
    val catalog =
        RealmCatalog(artifacts = routeFixtureCatalog.artifacts + RealmCatalog.extension("typewritermc:basic", SimpleActionEntry::class))

    val counter =
        setup("shop") {
            library {
                books.book("shop") {
                    pages.sequencePage("counter") {
                        val gone = elements.simpleActionEntry("gone") { name("gone") }
                        val kept = elements.simpleActionEntry("kept") { name("kept") }
                        val action =
                            elements.simpleActionEntry("action") {
                                name("action")
                                triggers(listOf(linkTo(gone), linkTo(kept), linkTo(gone, Var.Value(false))))
                                refused(listOf(linkTo(gone)))
                            }
                        val gate =
                            elements.randomGateEntry("gate") {
                                name("gate")
                                links(listOf(linkTo(gone), linkTo(kept)).map { WeightedLink(it, weight = 3) })
                            }
                        Counter(gone, kept, action, gate)
                    }
                }
            }
        }

    test("deleting an entry takes out every link that led to it with all the link stores, and leaves the links beside it") {
        withSetup(counter, catalog = catalog) { counter ->
            waysOf(counter.action) shouldBe listOf(counter.gone, counter.kept, counter.gone).map { it.resource }

            commit(delete(counter.gone.resource)).shouldBeCommitted()

            waysOf(counter.action) shouldBe listOf(counter.kept.resource)
            waysOf(counter.action, "refused") shouldBe emptyList()
            waysOf(counter.gate, "links", "link", "to") shouldBe listOf(counter.kept.resource)
        }
    }

    test("a page is deleted with a link into it whose condition reads what another entry of that page gave") {
        val crossing =
            setup("crossing") {
                library {
                    books.book("crossing") crossing@{
                        pages.sequencePage("shore") {
                            val shore = this
                            this@crossing.pages.sequencePage("sea") {
                                val behind = shore.elements.simpleActionEntry("behind") { name("behind") }
                                val between =
                                    elements.simpleActionEntry("between") {
                                        name("between")
                                        triggers(listOf(linkTo(behind, Var.Computed(Formula("amount > 5")))))
                                    }
                                val first =
                                    shore.elements.simpleActionEntry("first") {
                                        name("first")
                                        inputs(listOf(EntryInput("amount", Type(intUse))))
                                        triggers(listOf(linkTo(between)))
                                    }
                                Triple(this@crossing.pages.idOf("shore").toSkir(), first, between)
                            }
                        }
                    }
                }
            }
        withSetup(crossing, catalog = catalog) { (shore, first, between) ->
            references(between.resource) shouldBe listOf(TextSpan(0, 6) to first.resource)

            commit(delete(shore)).shouldBeCommitted()

            waysOf(between) shouldBe emptyList()
        }
    }

    test("unlinking two entries takes out every link between them, and leaves both entries") {
        withSetup(counter, catalog = catalog) { counter ->
            link(Unlink, counter.action, UnlinkInput(counter.gone.id))
            link(Unlink, counter.gate, UnlinkInput(counter.gone.id))

            waysOf(counter.action) shouldBe listOf(counter.kept.resource)
            waysOf(counter.action, "refused") shouldBe emptyList()
            waysOf(counter.gate, "links", "link", "to") shouldBe listOf(counter.kept.resource)
            (counter.gone.resource in resources) shouldBe true
        }
    }

    test("a link leads only to an entry a chain can arrive at, never to one that begins a chain") {
        fun chat(next: SetupList<SequenceEntry>.(SetupHandle<EventEntry<FixtureHappening>>) -> Unit) =
            setup("chat") {
                library {
                    books.book("chat") {
                        pages.sequencePage("page") {
                            val event =
                                elements.eventEntry<FixtureHappening>("event", FixtureHappeningDefinition.id.use()) { name("event") }
                            elements.next(event)
                        }
                    }
                }
            }
        RealmFixture.core(catalog = catalog).use { realm ->
            val before = realm.resources
            val linked =
                chat { event ->
                    simpleActionEntry("action") {
                        name("action")
                        triggers(listOf(Link(Ref(event.id))))
                    }
                }

            shouldThrow<SetupRejected> { realm.withSetup(linked) }.problems.single() shouldContain "target_resource_type_mismatch"
            realm.resources shouldBe before
        }
    }
}

private class Counter(
    val gone: SetupHandle<SimpleActionEntry>,
    val kept: SetupHandle<SimpleActionEntry>,
    val action: SetupHandle<SimpleActionEntry>,
    val gate: SetupHandle<RandomGateEntry>,
)

/** Where the links that [entry] stores in [field] lead, each held [within] its item; null for one that leads nowhere. */
private fun RealmFixture.waysOf(
    entry: SetupHandle<*>,
    field: String = "triggers",
    vararg within: String = arrayOf("to"),
): List<ResourceId?> =
    resources.getValue(entry.resource).run {
        itemIds(field).map { item -> linkAt(within.fold(ValuePath.root.field(field).item(item), ValuePath::field))?.resource }
    }

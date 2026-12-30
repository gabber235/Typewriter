package com.typewritermc.realm.formula

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.audiences.AudienceEntry
import com.typewritermc.engine.audiences.AudienceEntryDefinition
import com.typewritermc.engine.audiences.AudienceMembership
import com.typewritermc.engine.audiences.AudienceTree
import com.typewritermc.engine.audiences.InAudienceKey
import com.typewritermc.engine.audiences.InAudienceLiveShape
import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.pages.UseBook
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.formula.Var
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.BookImport
import com.typewritermc.library.Imports
import com.typewritermc.library.Reusable
import com.typewritermc.library.book
import com.typewritermc.library.connects
import com.typewritermc.library.imports
import com.typewritermc.library.inlet
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.outlet
import com.typewritermc.library.reuse
import com.typewritermc.live.LiveAnswer
import com.typewritermc.realm.testing.publishToEngine
import com.typewritermc.realm.testing.setType
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.SetupList
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.connected
import com.typewritermc.testkit.setup.useOf
import com.typewritermc.types.Ref
import com.typewritermc.types.Type
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

private typealias Child = Ref<AudienceTree.Parent, AudienceEntry>

/** An audience that holds everyone its parents hold, or nobody. */
private fun SetupList<AudienceEntry>.audience(
    key: String,
    holds: Boolean = true,
    children: Set<Child> = emptySet(),
): SetupHandle<AudienceEntry> =
    formulaAudienceEntry(key) {
        name(key)
        criterion(Var.Value(holds))
        // The setup stores a reference as it is, which a handle cannot say when it goes through an inlet.
        @Suppress("UNCHECKED_CAST")
        this.children = children as Set<SetupHandle<AudienceEntry>>
    }

/** An audience tree that goes into uses of a book through its inlet, and on behind each of them. */
val ReusedBookAudienceTest by testSuite {
    test("an audience in a use holds who is linked to its inlet, and what hangs behind an outlet holds who reaches it") {
        val children =
            setType(
                AudienceTree.Parent.Definition.id
                    .use(listOf(AudienceEntryDefinition.id.use())),
            )
        val audiences = linkedMapOf<String, ResourceIdentity<AudienceEntry>>()
        val content =
            setup("reused-audience") {
                library {
                    val gate =
                        books.book("gate") {
                            reuse(Reusable())
                            pages.manifestPage("seen") {
                                val seen = handle
                                val (behind, unreached) =
                                    listOf("behind", "unreached").map { key ->
                                        this@book.points.outlet(key) {
                                            name(key)
                                            page = seen
                                            placement = GraphPlacement()
                                            connects(Type(children))
                                        }
                                    }
                                val inside = elements.audience("inside", children = setOf(Ref(behind.id)))
                                val inlet =
                                    this@book.points.inlet("who") {
                                        name("who")
                                        page = seen
                                        placement = GraphPlacement()
                                        leadsTo = inside
                                    }
                                listOf(inside.id, inlet.id, behind.id, unreached.id)
                            } to handle
                        }
                    val (inside, inlet, behind, unreached) = gate.first
                    books.book("city") {
                        imports(Imports(books = listOf(BookImport(Ref(gate.second.id)))))
                        pages.manifestPage("audiences") {
                            fun use(key: String): SetupHandle<UseBook<Any>> {
                                val after = elements.audience("behind $key")
                                val never = elements.audience("unreached $key")
                                val given =
                                    arrayOf(
                                        connected(behind, children, setOf<Child>(Ref(after.id))),
                                        connected(unreached, children, setOf<Child>(Ref(never.id))),
                                    )
                                audiences["unreached $key"] = ResourceIdentity(never.id)
                                audiences["behind $key"] = ResourceIdentity(after.id)
                                return elements.use(key, gate.second, useOf(*given)).also {
                                    audiences["inside $key"] = ResourceIdentity(inside, InstancePath(listOf(it.id.value)))
                                }
                            }
                            val (closed, open) = listOf(use("closed"), use("open"))
                            use("unlinked")
                            elements.audience("nobody", holds = false, children = setOf(Ref(closed.id, inlet = inlet)))
                            elements.audience("everyone", children = setOf(Ref(open.id, inlet = inlet)))
                        }
                    }
                }
            }
        val alex = protagonist("alex")

        withSetup(content, catalog = chainCatalog) {
            settle()
            EventHarness(InAudienceLiveShape(), AudienceMembership()).use { events ->
                events.publish(publishToEngine().content)
                val inside =
                    audiences.mapValues { (_, audience) ->
                        val value = LiveValue(InAudienceKey(alex, audience))
                        events.observe(value)
                        value
                    }
                events.tick()

                inside.filterValues { events.read(it) is LiveAnswer.Present }.keys shouldBe
                    setOf("inside open", "behind open", "inside unlinked", "behind unlinked")
            }
        }
    }
}

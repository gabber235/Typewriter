package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.audiences.AudienceEntry
import com.typewritermc.engine.audiences.FormulaAudienceEntry
import com.typewritermc.engine.audiences.children
import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.formula
import com.typewritermc.engine.events.formulaEventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.pages.ManifestEntry
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.computed
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.publicationBlockers
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.Setup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.SetupList
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** An audience whose criterion needs to know who is in that same audience has no answer, so it cannot be published. */
val LiveSelfReadsTest by testSuite {
    fun criterionOf(audience: ResourceId) = ValueLocation.of(audience, ValuePath.root.field("criterion").field("formula"))

    /** Checks that exactly the criteria of [refused] are refused, as a finding there and at publish. */
    fun refuses(
        name: String,
        content: Setup<Map<String, ResourceId>>,
        vararg refused: String,
    ) = test(name) {
        withSetup(content, catalog = routeFixtureCatalog) { named ->
            settle()
            named.values.flatMap { errorsOn(it) }.map { it.code to it.primary } shouldContainExactlyInAnyOrder
                refused.map { "live_reads_itself" to criterionOf(named.getValue(it)) }
            blockersOf(named).map { it.code to it.primary } shouldContainExactlyInAnyOrder
                refused.map { "live_reads_itself" to criterionOf(named.getValue(it)) }
        }
    }

    refuses("reading its own members is refused", audiences("self-members", "a" to "a.members.size < 5"), "a")

    refuses("asking whether somebody is in it is refused", audiences("self-contains", "a" to "!a.contains(protagonist)"), "a")

    refuses("reading its own membership is refused", audiences("self-key", "a" to "!inAudience(a)"), "a")

    refuses("keeping itself under another name first is refused", audiences("self-let", "a" to "let it = a\nit.members.size < 5"), "a")

    refuses(
        "two audiences that read each other are both refused, and one that only reads them is not",
        audiences(
            "self-through-another",
            "a" to "b.members.size < 5",
            "b" to "inAudience(a)",
            "outside" to "a.members.size < 5",
        ),
        "a",
        "b",
    )

    refuses(
        "reading itself through a definition is refused",
        audiences("self-through-definition", "a" to "open", definitions = mapOf("open" to "a.members.size < 5")),
        "a",
    )

    refuses(
        "a parent that reads its child is refused, since being in the child takes being in the parent",
        audiences(
            "self-through-child",
            "child" to "considered.size > 1",
            "parent" to "child.members.size < 5",
            parentOf =
                "parent" to "child",
        ),
        "parent",
    )

    refuses(
        "an audience may read another one, its own parent and who can take a place",
        audiences(
            "distinct",
            "child" to "parent.members.size < 5 && other.contains(protagonist) && considered.size > 1",
            "other" to "considered.size > 1",
            "parent" to "inAudience(other)",
            parentOf = "parent" to "child",
        ),
    )

    refuses(
        "a definition may read an audience that does not read it",
        audiences("apart", "a" to "considered.size > 1", definitions = mapOf("open" to "a.members.size < 5")),
    )

    test("an event that waits for a formula may read itself there and in its changes, since nothing live is about it") {
        val reached =
            setup("self-event") {
                library {
                    books.book("story") {
                        pages.staticPage("progress") {
                            elements.variable<Protagonist, String>("last_reached", ProtagonistDefinition.id.use(), textUse) {
                                keys(perPlayer)
                                name("last_reached")
                                holds(oneValue(textUse, Var.Value("")))
                            }
                        }
                        pages.sequencePage("events") {
                            elements
                                .formulaEventEntry("reached") {
                                    name("reached")
                                    formula(Var.Computed(Formula("let it = reached\nlast_reached != it.name")))
                                    changes(Var.Computed(Formula("let it = reached\nlast_reached = it.name")))
                                }.id
                                .toSkir()
                        }
                    }
                }
            }
        withSetup(reached, catalog = routeFixtureCatalog) { event ->
            settle()
            errorsOn(event).map { it.code to it.primary }.shouldBeEmpty()
            blockersOf(mapOf("reached" to event)).map { it.code to it.primary }.shouldBeEmpty()
        }
    }

    test("changing the criterion away from its own members lets it publish again") {
        val before = audiences("self-fixed", "a" to "a.members.size < 5", "b" to "considered.size > 1")
        val after = audiences("self-fixed", "a" to "b.members.size < 5", "b" to "considered.size > 1")
        withSetup(before, catalog = routeFixtureCatalog) { named ->
            blockersOf(named).map { it.code } shouldBe listOf("live_reads_itself")
            changeSetup(before, after)
            blockersOf(named).shouldBeEmpty()
        }
    }
}

/** What blocks publishing [named]. The fixture catalog has blockers of its own. */
private suspend fun RealmFixture.blockersOf(named: Map<String, ResourceId>) =
    publicationBlockers().filter { it.primary?.resource in named.values }

/** A book with [criteria] as audiences by name, of which [parentOf] names one parent and its child, and [definitions] of a Boolean. */
private fun audiences(
    name: String,
    vararg criteria: Pair<String, String>,
    definitions: Map<String, String> = emptyMap(),
    parentOf: Pair<String, String>? = null,
): Setup<Map<String, ResourceId>> =
    setup(name) {
        library {
            books.book("audiences") {
                val named = linkedMapOf<String, ResourceId>()
                pages.staticPage("definitions") {
                    definitions.forEach { (key, source) ->
                        named[key] =
                            elements
                                .definition<Any?>(key, booleanUse) {
                                    name(key)
                                    value(input = computed(source))
                                }.id
                                .toSkir()
                    }
                }
                pages.manifestPage("audiences") {
                    val inside = parentOf?.let { (_, child) -> elements.formulaAudience(child, criteria.toMap().getValue(child)) }
                    inside?.let { named[parentOf.second] = it.id.toSkir() }
                    criteria.filter { (key) -> key != parentOf?.second }.forEach { (key, criterion) ->
                        val audience = elements.formulaAudience(key, criterion, setOfNotNull(inside.takeIf { key == parentOf?.first }))
                        named[key] = audience.id.toSkir()
                    }
                }
                named
            }
        }
    }

private fun SetupList<ManifestEntry>.formulaAudience(
    key: String,
    source: String,
    inside: Set<SetupHandle<AudienceEntry>> = emptySet(),
): SetupHandle<FormulaAudienceEntry> =
    formulaAudienceEntry(key) {
        name(key)
        children = inside
        criterion(Var.Computed(Formula(source)))
    }

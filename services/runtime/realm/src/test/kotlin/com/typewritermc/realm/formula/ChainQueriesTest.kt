package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.RefusalDefinition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.refused
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.events.InteractionContext
import com.typewritermc.extensions.basic.entries.sequence.actions.SimpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.condition
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.formula.Formula
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.Var
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.chain.Presence
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.delete
import com.typewritermc.realm.testing.displayOf
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.references
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.setFormula
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.SetupList
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningDefinition
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** What an entry of a draft can read of the entries before it, which follows the links as a creator edits them. */
val ChainQueriesTest by testSuite {
    val event = DeclaredOutput("event", FixtureHappeningDefinition.id.use())
    val refusal = DeclaredOutput("refusal", RefusalDefinition.id.use())
    val content =
        setup("chain-outputs") {
            library {
                books.book("harbour") {
                    pages.sequencePage("crossing") {
                        val end = elements.step("end")
                        val refused = elements.step("refused", next = listOf(linkTo(end)))
                        val start = elements.happening("start", next = listOf(linkTo(end)), otherwise = listOf(linkTo(refused)))
                        val alone = elements.step("alone")
                        mapOf("end" to end, "refused" to refused, "start" to start, "alone" to alone)
                            .mapValues { (_, handle) -> handle.id.toSkir() }
                    }
                }
            }
        }

    /** What [entry] can read, by the name of the entry that gives it. */
    fun RealmFixture.found(
        entries: Map<String, ResourceId>,
        entry: String,
    ): Map<Pair<String, DeclaredOutput>, Presence>? {
        val names = entries.entries.associate { (name, id) -> id.value to name }
        return readNow(ChainOutputsAt(entries.getValue(entry)))
            ?.all
            ?.mapKeys { (produced, _) -> names.getValue(produced.producer.resource.value) to produced.output }
    }

    test("an entry can read what the entries on any way to it give, and loses it with the entry that led there") {
        withSetup(content, catalog = chainCatalog) { entries ->
            found(entries, "start") shouldBe emptyMap()
            found(entries, "alone") shouldBe null
            found(entries, "refused") shouldBe mapOf(("start" to event) to Presence.Always, ("start" to refusal) to Presence.Always)
            found(entries, "end") shouldBe mapOf(("start" to event) to Presence.Always, ("start" to refusal) to Presence.Sometimes)

            commit(delete(entries.getValue("refused"))).shouldBeCommitted()

            found(entries, "end") shouldBe mapOf(("start" to event) to Presence.Always)
        }
    }

    val formulas =
        setup("chain-output-names") {
            library {
                books.book("harbour") {
                    pages.sequencePage("crossing") {
                        fun reading(
                            key: String,
                            source: String,
                        ) = elements.step(key, condition = Var.Computed(Formula(source)))
                        val short = reading("short", "protagonist == null")
                        val named = reading("named", "start.event.protagonist == null")
                        val start = elements.happening("start", next = listOf(linkTo(short), linkTo(named)))
                        mapOf("short" to short, "named" to named, "start" to start, "other" to elements.happening("other"))
                            .mapValues { (_, handle) -> handle.id.toSkir() }
                    }
                }
            }
        }

    fun RealmFixture.outputOf(entry: ResourceId): String? =
        readNow(FormulasOf(entry))
            .single()
            .formula.references
            .single()
            .output

    /** The ways to write the event of an earlier entry that completion offers at the start of the formula of [entry]. */
    fun RealmFixture.offeredAt(entry: ResourceId): List<String> {
        val at = readNow(FormulasOf(entry)).single().at
        val offered = views.capture().use { lease -> lease.root.read { reads -> with(reads) { at.completions("event", 5) } } }
        return offered.orEmpty().map { it.label }.filter { it.endsWith(".event") }
    }

    test("saving a formula binds what an earlier entry gives, and a rename of that entry changes only text that names it") {
        withSetup(formulas, catalog = chainCatalog) { entries ->
            val start = entries.getValue("start")
            val short = entries.getValue("short")
            val named = entries.getValue("named")

            errorCodesOn(short) shouldBe emptyList()
            errorCodesOn(named) shouldBe emptyList()
            references(short) shouldBe listOf(TextSpan(0, 11) to start)
            outputOf(short) shouldBe "event"
            references(named) shouldBe listOf(TextSpan(0, 5) to start)
            outputOf(named) shouldBe null

            commit(rename(start, "departure")).shouldBeCommitted()

            displayOf(short) shouldBe "protagonist == null"
            displayOf(named) shouldBe "departure.event.protagonist == null"
            errorCodesOn(short) shouldBe emptyList()
        }
    }

    test("a removed link leaves the name bound to its entry and in error, and the link coming back mends it") {
        withSetup(formulas, catalog = chainCatalog) { entries ->
            val start = entries.getValue("start")
            val short = entries.getValue("short")
            val links = triggersOf(start)

            commit(setTriggers(start, triggersOf(short))).shouldBeCommitted()

            errorCodesOn(short) shouldBe listOf("formula_output_unavailable")
            references(short) shouldBe listOf(TextSpan(0, 11) to start)

            commit(setTriggers(start, links)).shouldBeCommitted()

            errorCodesOn(short) shouldBe emptyList()
        }
    }

    test("a removed link also leaves a name after its entry in error, as an output that does not get here") {
        withSetup(formulas, catalog = chainCatalog) { entries ->
            val start = entries.getValue("start")
            val named = entries.getValue("named")

            commit(setTriggers(start, triggersOf(named))).shouldBeCommitted()

            errorCodesOn(named) shouldBe listOf("formula_output_unavailable")
            references(named) shouldBe listOf(TextSpan(0, 5) to start)
        }
    }

    test("a second entry that gives the same leaves a saved name alone, and offers a new one only after its entry") {
        withSetup(formulas, catalog = chainCatalog) { entries ->
            val start = entries.getValue("start")
            val short = entries.getValue("short")
            commit(setTriggers(entries.getValue("other"), triggersOf(start))).shouldBeCommitted()

            errorCodesOn(short) shouldBe emptyList()
            references(short) shouldBe listOf(TextSpan(0, 11) to start)
            offeredAt(short).toSet() shouldBe setOf("start.event", "other.event")

            commit(setFormula(short, "protagonist != null")).shouldBeCommitted()

            // Changing the comparison leaves the bound name untouched. Only a fresh name needs disambiguation.
            errorCodesOn(short) shouldBe emptyList()
            references(short) shouldBe listOf(TextSpan(0, 11) to start)
            commit(setFormula(short, "false")).shouldBeCommitted()
            commit(setFormula(short, "protagonist != null")).shouldBeCommitted()
            errorCodesOn(short) shouldBe listOf("formula_ambiguous_name")

            commit(setTriggers(start, triggersOf(short))).shouldBeCommitted()

            errorCodesOn(short) shouldBe emptyList()
            references(short) shouldBe listOf(TextSpan(0, 11) to entries.getValue("other"))
        }
    }

    test("deleting the entry a name comes from never hands the name to another entry that gives the same") {
        withSetup(formulas, catalog = chainCatalog) { entries ->
            val start = entries.getValue("start")
            val short = entries.getValue("short")
            commit(setTriggers(entries.getValue("other"), triggersOf(start))).shouldBeCommitted()
            commit(delete(start)).shouldBeCommitted()

            references(short) shouldBe listOf(TextSpan(0, 11) to null)
            outputOf(short) shouldBe "event"
            settle()
            errorsOn(short).single().code shouldBe "formula_deleted_reference"
            errorsOn(short).single().message shouldContain "The entry that gave `protagonist`"

            commit(setFormula(short, "protagonist != null")).shouldBeCommitted()
            references(short) shouldBe listOf(TextSpan(0, 11) to null)

            commit(setFormula(short, "false")).shouldBeCommitted()
            commit(setFormula(short, "protagonist != null")).shouldBeCommitted()
            references(short) shouldBe listOf(TextSpan(0, 11) to entries.getValue("other"))
        }
    }
}

/** The links [entry] stores, as its record holds them. */
private fun RealmFixture.triggersOf(entry: ResourceId): DataValue =
    views.capture().use { lease ->
        lease.root.resources
            .getValue(entry)
            .fields
            .single { it.name == "triggers" }
            .value
    }

private fun setTriggers(
    entry: ResourceId,
    links: DataValue,
): EditIntent = EditIntent.createSetValue(at = ValueLocation.of(entry, ValuePath.root.field("triggers")), value = links)

private fun SetupList<SequenceEntry>.happening(
    key: String,
    next: List<Link> = emptyList(),
    otherwise: List<Link> = emptyList(),
): SetupHandle<EventEntry<FixtureHappening>> =
    eventEntry<FixtureHappening>(key, FixtureHappeningDefinition.id.use()) {
        name(key)
        triggers(next)
        refused(otherwise)
    }

private fun SetupList<SequenceEntry>.step(
    key: String,
    next: List<Link> = emptyList(),
    condition: Var<Boolean, InteractionContext> = Var.Value(true),
): SetupHandle<SimpleActionEntry> =
    simpleActionEntry(key) {
        name(key)
        triggers(next)
        condition(condition)
    }

/** The catalog of a deployment whose chains have an action for a step. */
private val chainCatalog =
    RealmCatalog(artifacts = routeFixtureCatalog.artifacts + RealmCatalog.extension("typewritermc:basic", SimpleActionEntry::class))

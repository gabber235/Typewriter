package com.typewritermc.realm.formula

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.patch
import com.typewritermc.authoring.root
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.engine.audiences.AudienceEntry
import com.typewritermc.engine.audiences.AudienceMembership
import com.typewritermc.engine.audiences.FormulaAudienceEntry
import com.typewritermc.engine.audiences.InAudienceKey
import com.typewritermc.engine.audiences.InAudienceLiveShape
import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.events.ChangedWatchedBoolean_startHandler
import com.typewritermc.engine.events.CompiledContent
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.WatchedBooleanLiveShape
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.formula
import com.typewritermc.engine.events.formulaEventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.overrides.OverrideEntry
import com.typewritermc.engine.overrides.during
import com.typewritermc.engine.overrides.name
import com.typewritermc.engine.overrides.overrideEntry
import com.typewritermc.engine.overrides.result
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.engine.values.EngineState
import com.typewritermc.events.Param
import com.typewritermc.events.PriorityDefinition
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.priority
import com.typewritermc.events.ruleType
import com.typewritermc.extensions.basic.entries.sequence.actions.SimpleActionEntry
import com.typewritermc.formula.FilledInputDefinition
import com.typewritermc.formula.InputValue
import com.typewritermc.formula.InputValueDefinition
import com.typewritermc.formula.Var
import com.typewritermc.formula.books.usedBookType
import com.typewritermc.formula.execution.encodeRow
import com.typewritermc.formula.execution.overriddenRows
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.BookImport
import com.typewritermc.library.FilledPerUse
import com.typewritermc.library.Imports
import com.typewritermc.library.Reusable
import com.typewritermc.library.book
import com.typewritermc.library.imports
import com.typewritermc.library.inlet
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.reuse
import com.typewritermc.library.title
import com.typewritermc.live.LiveAnswer
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.edit.layer
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.publishToEngine
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.Setup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.SetupList
import com.typewritermc.setup.setup
import com.typewritermc.stored.AddedEventShape
import com.typewritermc.stored.ChangedEventShape
import com.typewritermc.stored.OF_USE
import com.typewritermc.stored.Place
import com.typewritermc.stored.RemovedEventShape
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.usePath
import com.typewritermc.testkit.setup.filled
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.testkit.setup.useOf
import com.typewritermc.types.Ref
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Instant

private val alex = protagonist("alex")

/** The copies of the variable [of] that some override changes now. */
private data class Overridden(
    val of: ResourceId,
) : Query<EngineState, Set<InstancePath>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Set<InstancePath> = overriddenRows(of, setOf(alex)) { Instant.fromEpochSeconds(0) }.map(Place::usePath).toSet()
}

/** An override of [variable]. */
private class Changed(
    val variable: String,
    val result: String,
    val during: String = "true",
)

/**
 * A book `gate` of which a city uses one in the `north`, which is haunted, and one in the `south`. In the book every gate that
 * is haunted reads as lit, and rings when it opens. The city has the overrides [changed], and an audience for each of [holding].
 */
private fun gates(
    changed: Map<String, Changed> = emptyMap(),
    holding: List<String> = emptyList(),
): Setup<Map<String, ResourceId>> =
    setup("reused-overrides") {
        val named = linkedMapOf<String, ResourceId>()

        fun SetupList<OverrideEntry<Any?>>.overrides(all: Map<String, Changed>) =
            all.forEach { (key, change) ->
                named[key] =
                    overrideEntry<Any?>(key, if (change.variable in listOf("level", "rings")) intUse else booleanUse) {
                        name(key)
                        variable = SetupHandle(named.getValue(change.variable).toResourceId())
                        during(Var.Computed(boundFormula(change.during, named)))
                        result(Var.Computed(boundFormula(change.result, named)))
                    }.id.toSkir()
            }

        fun SetupList<FormulaAudienceEntry>.audiences(criteria: List<String>) =
            criteria.forEach { criterion ->
                named["who $criterion"] =
                    formulaAudienceEntry("who $criterion") {
                        name("who $criterion")
                        criterion(Var.Computed(boundFormula(criterion, named)))
                    }.id.toSkir()
            }

        library {
            val gate =
                books.book("gate") {
                    title("Gate")
                    val haunted =
                        pages.staticPage("state") {
                            for ((key, type, start) in listOf(
                                Triple("open", booleanUse, false),
                                Triple("lit", booleanUse, false),
                                Triple("level", intUse, 1),
                            )) {
                                named[key] =
                                    elements
                                        .variable<Unit, Any>(key, ScalarKind.UNIT.use, type) {
                                            name(key)
                                            holds(oneValue(type, Var.Value(start)))
                                        }.id
                                        .toSkir()
                            }
                            named["rings"] =
                                elements
                                    .variable<Protagonist, Int>("rings", ProtagonistDefinition.id.use(), intUse) {
                                        name("rings")
                                        keys(perPlayer)
                                        holds(oneValue(intUse, Var.Value(0)))
                                    }.id
                                    .toSkir()
                            elements.definition<Boolean>("haunted", booleanUse) {
                                name("haunted")
                                value(Var.Value(false))
                            }
                        }
                    named["haunted"] = haunted.id.toSkir()
                    reuse(
                        Reusable(
                            filled = listOf(FilledPerUse(Ref(haunted.id), required = false)),
                            shown = listOf("open", "level").mapTo(linkedSetOf()) { Ref(named.getValue(it).toResourceId()) },
                        ),
                    )
                    pages.manifestPage("seen") {
                        val seen = handle
                        elements.overrides(
                            mapOf(
                                "glow" to Changed("lit", "true", during = "haunted"),
                                "near" to Changed("rings", "value + 1"),
                            ),
                        )
                        this@book.points.inlet("who") {
                            name("who")
                            page = seen
                            placement = GraphPlacement()
                            leadsTo = SetupHandle(named.getValue("near").toResourceId())
                        }
                        elements.audiences(listOf("lit", "open"))
                    }
                    pages.sequencePage("events") {
                        val sequence = handle
                        val rung = elements.step("rung")
                        elements.formulaEventEntry("opened") {
                            name("opened")
                            formula(Var.Computed(boundFormula("open", named)))
                            triggers(listOf(Link(Ref(rung.id))))
                        }
                        elements.variableEventEntry<Unit, Int>("on level", ScalarKind.UNIT.use, intUse) {
                            name("on level")
                            variable = SetupHandle(named.getValue("level").toResourceId())
                        }
                        // A use can only stand on a page of a kind that something can connect on.
                        this@book.points.inlet("ring_it") {
                            name("ring_it")
                            page = sequence
                            placement = GraphPlacement()
                            leadsTo = rung
                        }
                    }
                    named["Gate"] = handle.id.toSkir()
                    handle to haunted.id
                }
            books.book("city") {
                named["city"] = handle.id.toSkir()
                imports(Imports(books = listOf(BookImport(Ref(gate.first.id)))))
                pages.sequencePage("gates") {
                    named["north"] =
                        elements.use("north", gate.first, useOf(filled(gate.second, booleanUse, Var.Value(true)))).id.toSkir()
                    named["south"] = elements.use("south", gate.first).id.toSkir()
                }
                pages.manifestPage("sky") {
                    elements.overrides(changed)
                    elements.audiences(holding)
                }
            }
        }
        named
    }

/** Says in the For of the override [entry] that its [key] of [type] is what [source] gives. */
private suspend fun RealmFixture.say(
    entry: String,
    key: String,
    type: TypeUse,
    source: String,
    named: Map<String, ResourceId>,
) {
    val line = InputValue<Any?>(key, Var.Computed(boundFormula(source, named)))
    val item = ListItem(id = ItemId(value = "line"), value = encoder.encode(InputValueDefinition.id.use(listOf(type)), line))
    val list = StandardTypes.list.namedUse(listOf(FilledInputDefinition.id.use()))
    val at = ValueLocation.of(named.getValue(entry)).field("keys")
    commit(EditIntent.createSetValue(at = at, value = DataValue.named(list, DataValue.listValue(listOf(item))))).shouldBeCommitted()
}

/** Publishes [content], where [opened] is all that was ever saved: that the gate of this use is open. */
private fun EventHarness.publish(
    content: CompiledContent,
    named: Map<String, ResourceId>,
    opened: InstancePath? = null,
) {
    val codec = StoredCodec(content.values.catalog, content.values.bindings)

    fun place(
        variable: String,
        copy: InstancePath,
    ) = variableValue(ResourceIdentity<Variable<Unit, Any>>(named.getValue(variable).toResourceId(), copy), Unit).place
    val asked = listOf("open", "lit", "level").flatMap { variable -> named.uses().map { codec.wire(place(variable, it)) } }
    val saved = opened?.let { place("open", it) }
    stored(asked.toSet(), listOfNotNull(saved).associate { codec.wire(it) to codec.encodeRow(content.values.execution, it, true) })
    // This looks at everything again, so it comes after what is saved.
    publish(content)
}

private fun Map<String, ResourceId>.uses() = listOf("north", "south").map { InstancePath(listOf(getValue(it).value)) }

/** Overrides in a reusable book and those outside of it that change what one of its variables reads as. */
val ReusedBookOverridesTest by testSuite {
    test("an override in a reusable book counts for its own use, and one outside for every use or for the one it names") {
        val changed =
            mapOf(
                "storm" to Changed("open", "true"),
                "every" to Changed("level", "value + 10"),
                "southern" to Changed("level", "value + 100", during = "gate == south"),
            )
        val holding = listOf("north.open", "south.open", "north.level == 11", "south.level == 111")
        withSetup(gates(changed, holding), catalog = chainCatalog) { named ->
            say("storm", OF_USE, usedBookType(named.getValue("Gate")), "north", named)
            settle()
            changed.keys.associateWith { key -> readNow(ContentFindings(named.getValue(key))).map { it.code } } shouldBe
                mapOf("storm" to emptyList(), "every" to listOf("override_priority"), "southern" to listOf("override_priority"))

            EventHarness(InAudienceLiveShape(), AudienceMembership()).use { events ->
                events.publish(publishToEngine().content, named)
                val (north, south) = named.uses()
                val audiences =
                    holding.map { it to InstancePath() } +
                        listOf("lit", "open").flatMap { listOf(it to north, it to south) }
                val inside =
                    audiences.associateWith { (criterion, path) ->
                        val audience = ResourceIdentity<AudienceEntry>(named.getValue("who $criterion").toResourceId(), path)
                        LiveValue(InAudienceKey(alex, audience)).also(events::observe)
                    }
                val rows = listOf("open", "level", "lit").associateWith { Overridden(named.getValue(it)).also(events::observe) }
                events.tick()

                inside.filterValues { events.read(it) is LiveAnswer.Present }.keys shouldBe
                    setOf(
                        "north.open" to InstancePath(),
                        "north.level == 11" to InstancePath(),
                        "south.level == 111" to InstancePath(),
                        "lit" to north,
                        "open" to north,
                    )
                // What the realm is told of, whether or not its During holds.
                rows.mapValues { (_, copies) -> events.read(copies) } shouldBe
                    mapOf("open" to setOf(north), "level" to setOf(north, south), "lit" to setOf(north, south))
            }
        }
    }

    test("an override in a reusable book has the priority set closest to its use") {
        withSetup(gates(), catalog = chainCatalog) { named ->
            for ((target, priority) in listOf("city" to 10, "north" to 20)) {
                val scope = ConfigurationScope.Targeted(setOf(Ref(named.getValue(target).toResourceId())))
                commit(*layer(target, scope, PriorityDefinition, PriorityDefinition.patch { priority(priority) }).toTypedArray())
                    .shouldBeCommitted()
            }
            settle()
            val glow = named.getValue("glow").toResourceId()
            val entries = publishToEngine().content.entries(OverrideEntry::class, null).filter { it.id.resource == glow }
            entries.associate { it.id.path to it.priority } shouldBe named.uses().zip(listOf(20, 10)).toMap()
        }
    }

    test("an override that is reached through an inlet hangs under an audience, so somebody is inside it") {
        withSetup(gates(), catalog = chainCatalog) { named ->
            val key = record(named.getValue("rings")).valueAt(ValuePath.root.field("keys"))?.unwrapNamed() as DataValue.ListValueWrapper
            say(
                "near",
                key.value.items
                    .single()
                    .id.value,
                ProtagonistDefinition.id.use(),
                "protagonist",
                named,
            )
            readNow(ContentFindings(named.getValue("near"))).map { it.code } shouldBe emptyList()
        }
    }

    test("a formula event in a reusable book starts in the use whose value changed, and in no other") {
        val rung = CopyOnWriteArrayList<InstancePath>()
        val going =
            after(TriggeredEvent::class, Param.Triggered(SimpleActionEntry::class.ruleType())) { _, values ->
                @Suppress("UNCHECKED_CAST")
                val step = values.single() as Triggered<SimpleActionEntry>
                rung += step.resource.path
                step.complete()
            }
        withSetup(gates(), catalog = chainCatalog) { named ->
            settle()
            val shapes = arrayOf(WatchedBooleanLiveShape(), AddedEventShape(), ChangedEventShape(), RemovedEventShape())
            EventHarness(*shapes, ChangedWatchedBoolean_startHandler(), going, held = setOf(alex)).use { events ->
                val content = publishToEngine().content
                events.publish(content, named)
                repeat(3) { events.tick() }
                rung shouldBe emptyList()

                events.publish(content, named, opened = named.uses().first())
                repeat(3) { events.tick() }
                rung shouldBe listOf(named.uses().first())
            }
        }
    }
}

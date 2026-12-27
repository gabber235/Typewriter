@file:OptIn(com.typewritermc.authoring.GeneratedSdkApi::class)

package com.typewritermc.engine.values

import com.typewritermc.authoring.ConcreteRecord
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.authoring.Patch
import com.typewritermc.authoring.field
import com.typewritermc.authoring.height
import com.typewritermc.authoring.of
import com.typewritermc.authoring.patch
import com.typewritermc.authoring.root
import com.typewritermc.authoring.width
import com.typewritermc.authoring.x
import com.typewritermc.authoring.y
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.configurations.ConfigurationSet
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.Configurations
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.configurations.configured
import com.typewritermc.configurations.realmConfiguration
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.EventEntryDefinition
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.pages.Definition
import com.typewritermc.engine.pages.DefinitionDefinition
import com.typewritermc.engine.pages.SequencePageDefinition
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.runtime.testing.edge
import com.typewritermc.engine.runtime.testing.key
import com.typewritermc.engine.values.testing.EngineValues
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.SaidDefinition
import com.typewritermc.engine.values.testing.TestClock
import com.typewritermc.engine.values.testing.book
import com.typewritermc.engine.values.testing.computedPart
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.instant
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.sequencePage
import com.typewritermc.events.Context
import com.typewritermc.events.EventContext
import com.typewritermc.events.Param
import com.typewritermc.events.RealmSettings
import com.typewritermc.events.RecordScope
import com.typewritermc.events.configuration
import com.typewritermc.events.readAt
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Formula
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.Var
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.formula.values.OwnerChain
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.BookPages
import com.typewritermc.library.PageDefinition
import com.typewritermc.library.condition
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.functionUse
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Instant

/** Published entries' formulas evaluate on the engine, over the publication applied now. */
val EngineEvaluationTest by testSuite {
    val alex = protagonist("alex")
    val hello = Context.EMPTY.with(Said(alex, "hello there"))
    val bye = Context.EMPTY.with(Said(alex, "bye"))

    test("a Kotlin callable follows the current publication on every invocation") {
        val signature = functionUse(parameters = listOf("level" to int), result = int)

        fun publication(body: String) = FormulaPublication(definition("score", signature, Var.Value(formula(body))))
        val engine = EngineValues().publish(publication("level * 2"))
        val entry = engine.candidate<Definition<(Int) -> Int>>("score", hello)
        val score = entry.readAt<suspend (Int) -> Int>(ValuePath.root.field("value"))
        score(4) shouldBe 8
        engine.publish(publication("level + 9"))
        score(4) shouldBe 13
        engine.publish(publication("level / 0"))
        shouldThrow<FormulaReadException> { score(4) }
    }

    test("two declarations cannot alias the same configuration use") {
        val style = realmConfiguration(GraphPlacementDefinition)
        val catalog = FixtureCatalog(uses = mapOf("title" to style, "caption" to style))
        shouldThrow<IllegalArgumentException> {
            FormulaPublication(book("main", Var.Value(true)), catalog = catalog)
        }.message shouldContain "title"
    }

    test("a literal with a contextual type can be read outside an entry") {
        val style = BookDefinition
        val scope = configuredRealm(style, style.patch { condition(true) })
        scope.condition() shouldBe true
    }

    test("a realm formula needs only the player inputs it reads") {
        val style = BookDefinition
        val scope = configuredRealm(style, style.patch { condition(Var.Computed(formula("true"))) })
        scope.condition() shouldBe true
    }

    test("a projected child uses its own native binding") {
        val style = DefinitionDefinition.of(GraphPlacementDefinition)
        val scope = configuredRealm(style, style.patch { value(Var.Value(GraphPlacement(x = 11))) })
        val root = scope.recordRoot
        root.reader.read(root, ValuePath.root.field("value").field("x")) shouldBe 11
    }

    test("a published value with computed parts is read whole and by part, and fails at the part that fails") {
        val style = DefinitionDefinition.of(GraphPlacementDefinition)
        val value = ValuePath.root.field("value")

        fun placed(width: String) =
            configuredRealm(
                style,
                style.patch { value(Var.Value(GraphPlacement(y = 2))) },
                mapOf(
                    COMPUTED_PLACEMENT.field("x") to computedPart(int, "2 + 3"),
                    COMPUTED_PLACEMENT.field("width") to computedPart(int, width),
                ),
            ).recordRoot

        val root = placed(width = "4")
        root.reader.read(root, value) shouldBe GraphPlacement(x = 5, y = 2, width = 4)
        root.reader.read(root, value.field("x")) shouldBe 5

        val broken = placed(width = "1 / 0")
        for (read in listOf(value, value.field("width"))) {
            val failure = shouldThrow<FormulaReadException> { broken.reader.read(broken, read) }
            failure.reason shouldBe FormulaFailure.DivisionByZero
            failure.message shouldContain "${ValueLocation.of(ResourceId("base"), COMPUTED_PLACEMENT.field("width"))}"
        }
        broken.reader.read(broken, value.field("x")) shouldBe 5
    }

    test("a rejected configuration replacement leaves the event runtime on the previous publication") {
        val style = GraphPlacementDefinition
        val catalog = FixtureCatalog(uses = mapOf("layout" to EventEntryDefinition.of(SaidDefinition).configured(style)))

        fun publication(complete: Boolean) =
            FormulaPublication(
                saidEntry("welcome"),
                PublishedResource("settings", ConfigurationsDefinition.typeUse, Configurations(listOf(Ref(ResourceId("base"))))),
                PublishedResource(
                    "base",
                    ConfigurationSetDefinition.of(style).typeUse,
                    ConfigurationSet(
                        Ref(ResourceId("settings")),
                        "base",
                        ConfigurationScope.Targeted(setOf(Ref(ResourceId("welcome")))),
                        style.patch {
                            if (complete) x(1)
                            y(2)
                            width(3)
                            height(4)
                        },
                    ),
                ),
                catalog = catalog,
            ).content()
        EventHarness().use { events ->
            val previous = publication(true)
            events.publish(previous)
            val candidate = publication(false)
            shouldThrow<IllegalArgumentException> { events.publish(candidate) }.message shouldContain "layout"
            events.read(AppliedContent) shouldBe previous
        }
    }

    test("entry and realm bindings read one publication through the generated accessor") {
        val style = GraphPlacementDefinition
        val local = EventEntryDefinition.of(SaidDefinition).configured(style)
        val global = realmConfiguration(style)
        val catalog = FixtureCatalog(uses = mapOf("local" to local, "global" to global))
        val section = ResourceId("settings")

        fun settings(
            id: String,
            scope: ConfigurationScope,
            x: Int,
        ) = PublishedResource(
            id,
            ConfigurationSetDefinition.of(style).typeUse,
            ConfigurationSet(
                Ref(section),
                id,
                scope,
                style.patch {
                    x(x)
                    y(1)
                    width(2)
                    height(3)
                },
            ),
        )

        fun publication(x: Int) =
            FormulaPublication(
                saidEntry("welcome"),
                PublishedResource(
                    section.value,
                    ConfigurationsDefinition.typeUse,
                    Configurations(listOf(Ref(ResourceId("base")), Ref(ResourceId("custom")))),
                ),
                settings("base", ConfigurationScope.Realm, 5),
                settings("custom", ConfigurationScope.Targeted(setOf(Ref(ResourceId("welcome")))), x),
                catalog = catalog,
            )
        val engine = EngineValues().publish(publication(9))
        val entry = engine.candidate<EventEntry<Said>>("welcome", hello)
        val appearance = entry.configuration(local)
        appearance.x() shouldBe 9
        val pokes = plainSource(Poke::class)
        val seen = mutableListOf<Int>()
        EventHarness(
            pokes,
            after(Poke::class, Param.Value("settings", kotlin.reflect.typeOf<RealmSettings>())) { _, values ->
                seen += (values.single() as RealmSettings).configuration(global).x()
            },
        ).use { events ->
            events.publish(publication(9).content())
            pokes.fire(Poke(protagonist("alex")))
            events.tick()
            seen shouldBe listOf(5)
        }
        engine.publish(publication(12))
        appearance.x() shouldBe 12
    }

    test("the execution catalog keeps the default declared on the page contract") {
        val catalog = FormulaPublication(book("main", Var.Value(true))).content().values.catalog
        val page = (catalog.resolve(SequencePageDefinition.id.use()) as Resolution.Ready).value
        page.schema.fields
            .single { it.key == "priority" }
            .fallback
            ?.owner
            ?.definition shouldBe PageDefinition.id
    }

    test("a publication moves a page to its new owner without retaining its old chain") {
        fun publication(owner: String) =
            FormulaPublication(
                book("first", Var.Value(true)),
                book("second", Var.Value(true)),
                sequencePage("page", owner),
                edges = listOf(edge(BookPages.id).copy(source = key(owner), target = key("page"))),
            )
        val engine = EngineValues().publish(publication("first"))
        publication("first")
            .content()
            .values.execution
            .owner(key("page").source) shouldBe key("first").source
        val owners = OwnerChain(key("page").source)
        engine.graph.observe(owners).use {
            engine.graph.read(owners) shouldBe listOf(key("first").source)
            engine.publish(publication("second"))
            engine.graph.read(owners) shouldBe listOf(key("second").source)
        }
    }

    test("an entry's formula reads the event of its context") {
        val values =
            EngineValues().publish(
                FormulaPublication(
                    saidEntry("greeting", Var.Computed<Boolean, EventContext<Said>>(formula("event.message.indexOf(\"hello\") >= 0"))),
                ),
            )

        values.candidate<EventEntry<Said>>("greeting", hello).condition() shouldBe true
        values.candidate<EventEntry<Said>>("greeting", bye).condition() shouldBe false
        val step = hello.withInput("event", Said(alex, "bye"))
        values.candidate<EventEntry<Said>>("greeting", step).condition() shouldBe false
        values.candidate<EventEntry<Said>>("greeting", step.forNextStep()).condition() shouldBe true
    }

    test("an entry's formula reads the protagonist it runs for") {
        val values =
            EngineValues().publish(
                FormulaPublication(
                    saidEntry("greeting", Var.Computed<Boolean, EventContext<Said>>(formula("protagonist == event.protagonist"))),
                ),
            )

        values.candidate<EventEntry<Said>>("greeting", hello, subject = alex).condition() shouldBe true
        values.candidate<EventEntry<Said>>("greeting", hello, subject = protagonist("sam")).condition() shouldBe false
    }

    test("a formula reads the Definitions it names, and a Definition's formula the Definitions it names") {
        val publication =
            FormulaPublication(
                definition("base", int, Var.Value(3)),
                definition("bonus", int, Var.Computed<Int, DefinitionScope>(formula("base + 1", "base"))),
                saidEntry("greeting", Var.Computed<Boolean, EventContext<Said>>(formula("bonus * 2 == 8", "bonus"))),
            )

        EngineValues().publish(publication).candidate<EventEntry<Said>>("greeting", hello).condition() shouldBe true
    }

    test("everything one read evaluates sees one time") {
        val values =
            EngineValues(TestClock(step = 1.minutes)).publish(
                FormulaPublication(
                    definition("moment", instant, Var.Computed<Instant, DefinitionScope>(formula("now"))),
                    saidEntry("steady", Var.Computed<Boolean, EventContext<Said>>(formula("moment == now", "moment"))),
                ),
            )

        values.candidate<EventEntry<Said>>("steady", hello).condition() shouldBe true
    }

    test("each read of an entry's formula takes the time it is read at") {
        val clock = TestClock()
        val values =
            EngineValues(clock).publish(
                FormulaPublication(
                    definition("opening", instant, Var.Value(clock.evaluationTime() + 1.minutes)),
                    saidEntry("opened", Var.Computed<Boolean, EventContext<Said>>(formula("now >= opening", "opening"))),
                ),
            )
        val opened = values.candidate<EventEntry<Said>>("opened", hello)

        opened.condition() shouldBe false
        clock += 1.minutes
        opened.condition() shouldBe true
    }

    test("an entry reads a place inside what a formula of its publication gives, as one stored plainly") {
        val x =
            ValuePath.root
                .field("value")
                .field("value")
                .field("x")
        val placement = GraphPlacementDefinition.id.use()

        fun spot(value: Var<*, DefinitionScope>) = definition("spot", placement, value)

        fun computed(formula: Formula) = spot(Var.Computed<GraphPlacement, DefinitionScope>(formula))
        val source = definition("source", placement, Var.Value(GraphPlacement(x = 7)))
        val engine = EngineValues().publish(FormulaPublication(source, computed(formula("source", "source"))))

        engine.candidate<Definition<GraphPlacement>>("spot", hello).readAt<Int>(x) shouldBe 7
        engine.publish(FormulaPublication(spot(Var.Value(GraphPlacement(x = 9)))))
        engine.candidate<Definition<GraphPlacement>>("spot", hello).readAt<Int>(x) shouldBe 9
        engine.publish(FormulaPublication(computed(formula("missing"))))
        shouldThrow<FormulaReadException> {
            engine.candidate<Definition<GraphPlacement>>("spot", hello).readAt<Int>(x)
        }.message shouldContain "`missing` is unknown"
    }

    test("a formula with a problem fails its read with the problem") {
        val values =
            EngineValues().publish(
                FormulaPublication(saidEntry("greeting", Var.Computed<Boolean, EventContext<Said>>(formula("missing + 1 == 2")))),
            )

        shouldThrow<FormulaReadException> { values.candidate<EventEntry<Said>>("greeting", hello).condition() }.message shouldContain
            "`missing` is unknown"
    }
}

/** Where a configured Definition of a placement holds that placement. */
private val COMPUTED_PLACEMENT: ValuePath =
    ValuePath.root
        .field("values")
        .field("value")
        .field("value")

private fun <T> configuredRealm(
    style: ConcreteRecord<T>,
    patch: Patch<T>,
    parts: Map<ValuePath, DataValue> = emptyMap(),
): RecordScope<T> {
    val global = realmConfiguration(style)
    val catalog = FixtureCatalog(uses = mapOf("global" to global))
    val publication =
        FormulaPublication(
            PublishedResource("settings", ConfigurationsDefinition.typeUse, Configurations(listOf(Ref(ResourceId("base"))))),
            PublishedResource(
                "base",
                ConfigurationSetDefinition.of(style).typeUse,
                ConfigurationSet(Ref(ResourceId("settings")), "base", ConfigurationScope.Realm, patch),
                parts = parts,
            ),
            catalog = catalog,
        )
    return RealmSettings(EngineValues().publish(publication).graph.reader).configuration(global)
}

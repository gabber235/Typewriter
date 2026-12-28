package com.typewritermc.engine.values

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.EventEntryFields
import com.typewritermc.engine.events.EventOrigin
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventOutput
import com.typewritermc.engine.events.givenFrom
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.VariableDefinition
import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.stored.probe
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.StepEntry
import com.typewritermc.engine.values.testing.StepEntryFields
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.reading
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.events.Output
import com.typewritermc.events.readAt
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.check.OutputName
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.functionUse
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.type_catalog.ScalarKind
import java.time.Instant
import kotlin.reflect.typeOf
import kotlin.time.Duration

/** A formula reads what an entry before it gave the chain, by the name a creator writes, on the engine and on the realm. */
@OptIn(GeneratedSdkApi::class)
val ChainOutputFormulasTest by testSuite {
    val alex = protagonist("alex")
    val text = ScalarKind.TEXT.use

    fun said(message: String) = eventOutput(Said::class).of(Said(alex, message))

    fun Context.passed(
        entry: String,
        message: String,
    ) = producing(ResourceIdentity<EventEntry<Said>>(ResourceId(entry)), listOf(said(message)))

    fun graph() = EngineGraph(Engine(EngineId("local")), emptyMap(), DemandGrace(Duration.ZERO))

    /** What the step "reply" answers to [condition] on the one way there, on which "start" and those of [between] gave [context]. */
    suspend fun answer(
        condition: Formula,
        context: Context,
        between: List<String> = emptyList(),
        catalog: FixtureCatalog = FixtureCatalog.CORE,
    ): Boolean {
        val reply = stepEntry("reply", condition = Var.Computed(condition))
        val way = between + "reply"
        val steps = between.zip(way.drop(1)) { step, next -> stepEntry(step, next = listOf(next)) }
        val graph = graph()
        val start = saidEntry("start", next = way.take(1))
        graph.publish(FormulaPublication(start, *steps.toTypedArray(), reply, catalog = catalog).content())
        return Candidate(ResourceIdentity(ResourceId("reply")), reply.value as StepEntry, 0, alex, context, graph.reader)
            .readAt(StepEntryFields.condition.path)
    }

    /** What the event entry "start" answers to [condition] when a chain begins at it with [context]. */
    suspend fun answerFirst(
        condition: Formula,
        context: Context,
    ): Boolean {
        val start = saidEntry("start", Var.Computed(condition))
        val graph = graph()
        graph.publish(FormulaPublication(start).content())

        @Suppress("UNCHECKED_CAST")
        val entry = start.value as EventEntry<Said>
        return Candidate(ResourceIdentity(ResourceId("start")), entry, 0, alex, context, graph.reader).condition()
    }

    test("a step reads an earlier event after its entry's name and by a field of it") {
        val named = formula("start.event.message == \"hello\"", "start")
        val short = formula("message == \"hello\"").reading("message", producer = "start", output = "event")

        listOf(named, short).forEach { condition ->
            answer(condition, Context.EMPTY.passed("start", "hello")) shouldBe true
            answer(condition, Context.EMPTY.passed("start", "bye")) shouldBe false
        }
    }

    test("an event and what an entry gave of it each came from the server they happened on") {
        val elsewhere = EventOrigin(Engine(EngineId("dungeons")))
        val start = ResourceIdentity<EventEntry<Said>>(ResourceId("start"))
        val here = Context.EMPTY.withInput("event", Said(alex, "now")).passed("start", "earlier")
        val ofEvent = formula("event.engine == engine")
        val ofOutput = formula("start.event.engine == engine", "start")

        answerFirst(ofEvent, here) shouldBe true
        answerFirst(ofEvent, here.with(elsewhere)) shouldBe false
        answer(ofOutput, here.with(elsewhere)) shouldBe true
        answer(ofOutput, here.givenFrom(start, elsewhere)) shouldBe false
    }

    test("asking the server of an event fails when nothing says which other server sent it") {
        val sent = Context.EMPTY.withInput("event", Said(alex, "now")).with(EventOrigin(null))

        val refused = shouldThrow<FormulaReadException> { answerFirst(formula("event.engine == engine"), sent) }
        refused.message shouldContain "the server its event came from"
        answerFirst(formula("event.message == \"now\""), sent) shouldBe true
    }

    test("two entries that give the same type each keep their own value") {
        val condition = formula("one.word + two.word == \"onetwo\"", "one", "two")

        fun Context.saying(step: String) = producing(ResourceIdentity<StepEntry>(ResourceId(step)), listOf(wordOutput.of(step)))
        val context =
            Context.EMPTY
                .passed("start", "hello")
                .saying("one")
                .saying("two")

        answer(condition, context, between = listOf("one", "two"), catalog = FixtureCatalog(dynamics = listOf(Words))) shouldBe true
    }

    test("changes read what their own entry just gave, take along only what they read, and are made with it on the realm") {
        val changes = formula("last = event.message", "last").reading("event", producer = "start", output = "event")
        val start = saidEntry("start")

        @Suppress("UNCHECKED_CAST")
        val entry = (start.value as EventEntry<Said>).copy(changes = Var.Computed(changes))
        val last =
            PublishedResource(
                "last",
                VariableDefinition.id.use(listOf(ScalarKind.UNIT.use, text)),
                Variable<Unit, String>(Ref(ResourceId("page")), GraphPlacement(), "last", default = Var.Value("")),
                export = VariableFields.default.path,
            )
        val publication = FormulaPublication(start.copy(value = entry), last).content()
        val graph = graph()
        graph.publish(publication)
        val context = Context.EMPTY.passed("start", "hello")

        val operation = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, alex, context, graph.reader).changes()

        operation.inputs.keys.mapNotNull(OutputName::of) shouldBe listOf(OutputName(ResourceId("start"), "event"))
        val values = publication.values
        val codec = StoredCodec(values.catalog, values.bindings)
        val made = codec.probe(codec.encode(operation), StoredView(emptyMap(), emptyMap(), 0, true), WriteRun.first(Instant.EPOCH), values)
        made.refusal shouldBe null
        made.changes.values.single() shouldBe "hello"
    }

    fun Context.pricing(body: Formula) =
        producing(ResourceIdentity<EventEntry<Said>>(ResourceId("start")), listOf(said("hello"), priceOutput.of(body)))

    val prices = FixtureCatalog(dynamics = listOf(Prices))
    val priced = saidEntry("start", next = listOf("reply"))

    test("a function an entry gave is run by a later formula, with the arguments given there and the content published then") {
        val reply = stepEntry("reply", condition = Var.Computed(formula("start.price(3) == 35", "start")))
        val graph = graph()

        fun publish(base: Int) =
            graph.publish(
                FormulaPublication(priced, reply, definition("base", int, Var.Value(base)), catalog = prices).content(),
            )

        suspend fun answer(context: Context): Boolean =
            Candidate(ResourceIdentity(ResourceId("reply")), reply.value as StepEntry, 0, alex, context, graph.reader)
                .readAt(StepEntryFields.condition.path)
        val given = Context.EMPTY.pricing(formula("level * 10 + base", "base"))

        publish(base = 5)
        answer(given) shouldBe true
        answer(Context.EMPTY.pricing(formula("level * 10"))) shouldBe false
        publish(base = 6)
        answer(given) shouldBe false
        shouldThrow<FormulaReadException> { answer(Context.EMPTY.pricing(formula("level * nothing"))) }.message shouldContain "`nothing`"
    }

    test("changes keep a function an entry gave and run it where the realm makes them") {
        val changes = formula("last = start.price(3)", "last", "start")
        val reply = stepEntry("reply", changes = Var.Computed(changes))
        val last =
            PublishedResource(
                "last",
                VariableDefinition.id.use(listOf(ScalarKind.UNIT.use, int)),
                Variable<Unit, Int>(Ref(ResourceId("page")), GraphPlacement(), "last", default = Var.Value(0)),
                export = VariableFields.default.path,
            )
        val publication =
            FormulaPublication(priced, reply, last, catalog = prices).content()
        val graph = graph()
        graph.publish(publication)
        val context = Context.EMPTY.pricing(formula("level * 10"))

        val operation = Candidate(ResourceIdentity(ResourceId("reply")), reply.value as StepEntry, 0, alex, context, graph.reader).changes()

        val values = publication.values
        val codec = StoredCodec(values.catalog, values.bindings)
        val made = codec.probe(codec.encode(operation), StoredView(emptyMap(), emptyMap(), 0, true), WriteRun.first(Instant.EPOCH), values)
        made.refusal shouldBe null
        made.changes.values.single() shouldBe 30
    }
}

/** Kotlin gives a function as its stored body, which is how the realm and every engine keep one. */
private val priceOutput = Output<Formula>("price", typeOf<Formula>())

private val wordOutput = Output<String>("word", typeOf<String>())

/** Has every step give a word on the links it goes on through. */
private object Words : DynamicProvider {
    override fun Dynamics.register() {
        produces(StepEntryFields.triggers) { field("word", ScalarKind.TEXT.use) }
    }
}

/** Has every event entry give a price for a level on the links it goes on through. */
private object Prices : DynamicProvider {
    override fun Dynamics.register() {
        produces(EventEntryFields.triggers) { field("price", functionUse(parameters = listOf("level" to int), result = int)) }
    }
}

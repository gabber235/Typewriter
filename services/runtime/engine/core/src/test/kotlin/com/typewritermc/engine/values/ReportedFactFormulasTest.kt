package com.typewritermc.engine.values

import com.typewritermc.authoring.AppliedNativeArguments
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.discovery.GeneratedTypeProvider
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.EventOrigin
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.recordDefinition
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.Var
import com.typewritermc.formula.graph.DemandListener
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.EngineRun
import com.typewritermc.stored.Reported
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.engineRun
import com.typewritermc.types.GeneratedNativeField
import com.typewritermc.types.GeneratedRecordNativeBinding
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.declared
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.NativeBindingId
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import kotlin.reflect.KClass
import kotlin.time.Duration

/** A formula on a running engine reads what servers reported, its own and any other, from the rows the engine follows. */
val ReportedFactFormulasTest by testSuite {
    val here = Engine(EngineId("local"))
    val dungeons = Engine(EngineId("dungeons"))

    test("a condition follows only the report of the server its event came from, waits for it, and reads each later one") {
        coroutineScope {
            val running = RunningFormula("event.engine.currentRun == \"second\"", here)
            val answer = async(start = CoroutineStart.UNDISPATCHED) { running.answer(EventOrigin(dungeons)) }

            answer.isCompleted shouldBe false
            running.wanted shouldBe setOf(running.reportOf(dungeons))

            running.follow(EngineRun(dungeons, "second"))
            answer.await() shouldBe true

            running.follow(EngineRun(dungeons, "third"))
            running.answer(EventOrigin(dungeons)) shouldBe false
        }
    }

    test("the same condition answers by the server it runs on") {
        val source = "engine.currentRun == \"second\""
        val reports = arrayOf(EngineRun(here, "first"), EngineRun(dungeons, "second"))

        RunningFormula(source, here).apply { follow(*reports) }.answer() shouldBe false
        RunningFormula(source, dungeons).apply { follow(*reports) }.answer() shouldBe true
    }

    test("a server that never reported gives no value, which a formula can ask for") {
        val running = RunningFormula("event.engine.currentRun.orNull == null", here)

        running.follow(nothingFrom = setOf(dungeons))
        running.answer(EventOrigin(dungeons)) shouldBe true
        running.follow(EngineRun(dungeons, "first"))
        running.answer(EventOrigin(dungeons)) shouldBe false
    }
}

/** An engine on [engine] with one published entry whose condition is [source]. */
private class RunningFormula(
    source: String,
    engine: Engine,
) {
    /** The stored rows the engine wants followed now. */
    val wanted = mutableSetOf<StoredPlace>()

    private val entry = saidEntry("reply", Var.Computed(formula(source)))
    private val publication = FormulaPublication(entry, catalog = CATALOG).content()
    private val codec = StoredCodec(publication.values.catalog, publication.values.bindings)
    private val graph =
        EngineGraph(
            engine,
            emptyMap(),
            DemandGrace(Duration.ZERO),
            DemandListener { opened, closed ->
                wanted += opened.filterIsInstance<StoredRows>().map { it.query }
                wanted -= closed.filterIsInstance<StoredRows>().map { it.query }.toSet()
            },
        ).apply { publish(publication) }

    fun reportOf(engine: Engine): StoredPlace = codec.wire(engineRun(engine).place)

    /** The Realm holds exactly [reports], and nothing of the servers in [nothingFrom]. */
    fun follow(
        vararg reports: EngineRun,
        nothingFrom: Set<Engine> = emptySet(),
    ) {
        val rows = reports.associate { reportOf(it.engine) to codec.encode(it) }
        graph.followStored(StoredView(rows, emptyMap(), 0, true), rows.keys + nothingFrom.map(::reportOf))
    }

    /** What the condition says of an event from [origin], or from this engine without one. */
    suspend fun answer(origin: EventOrigin? = null): Boolean {
        val alex = protagonist("alex")
        val event = Context.EMPTY.withInput("event", Said(alex, "now"))
        val context = if (origin == null) event else event.with(origin)

        @Suppress("UNCHECKED_CAST")
        val said = entry.value as EventEntry<Said>
        return Candidate(ResourceIdentity(ResourceId("reply")), said, 0, alex, context, graph.reader).condition()
    }
}

/** What the test reads of a server: the run it reported. */
private data class RunFacts(
    val currentRun: String,
)

private object RunFactsDefinition : GeneratedTypeProvider {
    val id: TypeDefinitionId = TypeDefinitionId.declared("e1f0000000000000000000000000a0f1")

    override val definition: TypeDefinition = recordDefinition(id, "currentRun" to ScalarKind.TEXT.use.toTemplate())
    override val nativeClass: KClass<*> = RunFacts::class
    override val name: String = "RunFacts"
}

@OptIn(GeneratedSdkApi::class)
private object RunFactsBinding : NativeBindingFactory {
    override val definition: TypeDefinitionId = RunFactsDefinition.id
    override val provider: NativeBindingId = NativeBindingId(value = "test.run_facts")
    override val nativeClass: KClass<*> = RunFacts::class

    override fun bind(
        actual: CheckedType,
        arguments: AppliedNativeArguments,
    ): NativeBinding<*> =
        GeneratedRecordNativeBinding(
            checked = actual,
            provider = provider,
            signature = "test.run_facts",
            nativeClass = RunFacts::class,
            fields = listOf(GeneratedNativeField("currentRun", { arguments.resolver.bind(ScalarKind.TEXT.use) }, RunFacts::currentRun)),
            construct = { fields -> RunFacts(fields["currentRun"] as String) },
        )
}

/** Says what a server reported when it started, as a capability says what its servers report. */
private object Runs : DynamicProvider {
    private val runs =
        Reported<Engine, EngineRun, RunFacts>(
            key = Engine::class,
            report = EngineRun::class,
            fact = RunFacts::class,
            label = "server",
            named = { it.id.value },
            facts = { mapOf(it.engine to RunFacts(it.run)) },
        )

    override fun Dynamics.register() = reported(runs)
}

private val CATALOG = FixtureCatalog(listOf(RunFactsDefinition), listOf(RunFactsBinding), dynamics = listOf(Runs))

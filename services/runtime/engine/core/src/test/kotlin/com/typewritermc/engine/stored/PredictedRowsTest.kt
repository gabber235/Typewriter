package com.typewritermc.engine.stored

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.EventEntryFields
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.VariableDefinition
import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.TestClock
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.instant
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.things
import com.typewritermc.engine.values.testing.variable
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.formula.execution.thingType
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.IdDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.protocol.transport.generated.TRANSPORT_LIMITS
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.stored.BeginEngineRun
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.EngineRun
import com.typewritermc.stored.LARGEST_REPORT_BYTES
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.stored.engineRun
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.Type
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.nullable
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import okio.ByteString.Companion.toByteString
import skirout.editor.v1.stored.KeptCall
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.stored.StoredSubmission
import skirout.editor.v1.stored.SubmittedCall
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValuePath
import java.nio.file.Files
import java.time.Instant
import kotlin.time.Duration
import kotlin.time.Duration.Companion.hours

@OptIn(com.typewritermc.authoring.GeneratedSdkApi::class)
val PredictedRowsTest by testSuite {
    test("a locally refused portable Changes call fences all encoded identity inputs") {
        val fixture = saidEntry("start")

        @Suppress("UNCHECKED_CAST")
        val entry =
            (fixture.value as com.typewritermc.engine.events.EventEntry<com.typewritermc.engine.values.testing.Said>).copy(
                changes =
                    com.typewritermc.formula.Var.Computed(
                        com.typewritermc.engine.values.testing
                            .formula("require(false, \"local guard\")"),
                    ),
            )
        val values = FormulaPublication(fixture.copy(value = entry)).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val first = codec.encode(protagonist("first"))
        val second = codec.encode(protagonist("second"))

        fun input(value: skirout.editor.v1.type_catalog.DataValue) =
            skirout.editor.v1.typed_value.PortableValue.serializer.toJsonCode(
                skirout.editor.v1.typed_value.PortableValue(
                    actualType =
                        com.typewritermc.identity.ProtagonistDefinition.id
                            .use(),
                    payload = value,
                ),
            )
        val write =
            com.typewritermc.stored.Changes(
                "start",
                skirout.editor.v1.type_catalog.ValuePath.serializer.toJsonCode(
                    com.typewritermc.engine.events.EventEntryFields.changes.path,
                ),
                mapOf("protagonist" to input(first), "recipient" to input(second)),
            )
        val view = StoredView(emptyMap(), mapOf(first to "first-life", second to "second-life"), 0L, true, seen = 9)
        codec.probe(codec.encode(write), view, WriteRun.first(Instant.EPOCH), values).refusal shouldBe
            com.typewritermc.stored.Refused("local guard")
        val captured = codec.capture(write, view, WriteRun.first(Instant.EPOCH), values)
        val submission = StoredSubmission.serializer.fromBytes(captured.payload.toByteString())
        submission.lifetimes.associate { it.owner to it.token } shouldBe view.lifetimes
        submission.seen shouldBe 9
    }

    test("a write the transport cannot carry is refused before it could hold up later writes") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val player = protagonist("player")
        val view = StoredView(emptyMap(), mapOf(codec.encode(player) to "known"), 0L, true)
        val write = SelectPlaytestContent(player, "x".repeat(TRANSPORT_LIMITS.requestMaxBytes.toInt()))

        shouldThrow<CaptureRefused> { codec.capture(write, view, WriteRun.first(Instant.EPOCH)) }.message shouldBe CALL_TOO_LARGE
    }

    test("a report too large for one message is kept by its digest, and only its name waits in the queue") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val server = Engine(EngineId("server"))
        val view = StoredView(emptyMap(), mapOf(codec.encode(server) to "known"), 0L, true)

        fun report(bytes: Int) = BeginEngineRun(server, "x".repeat(bytes), after = null)
        val large = report(TRANSPORT_LIMITS.requestMaxBytes.toInt())

        val captured = codec.capture(large, view, WriteRun.first(Instant.EPOCH))

        val kept = captured.kept.shouldNotBeNull()
        DataValue.serializer.fromBytes(kept.toByteString()) shouldBe codec.encode(large)
        val submission = StoredSubmission.serializer.fromBytes(captured.payload.toByteString())
        submission.call shouldBe
            SubmittedCall.KeptWrapper(KeptCall(digest = ArtifactDigest.sha256(kept).value, size = kept.size.toLong()))
        submission.lifetimes.map { it.token } shouldBe listOf("known")
        codec.capture(report(1), view, WriteRun.first(Instant.EPOCH)).kept shouldBe null
        // The engine shows what the realm made of it, and predicts nothing until then.
        DurableOutbox(Files.createTempDirectory("report").resolve("queue"), 4).use { outbox ->
            outbox.admit(captured.payload)
            codec.predicted(view, outbox.predictions()) shouldBe emptyMap()
        }

        shouldThrow<CaptureRefused> { codec.capture(report(LARGEST_REPORT_BYTES), view, WriteRun.first(Instant.EPOCH)) }
            .message shouldBe CALL_TOO_LARGE
    }

    test("without a publication a waiting begin shows, unless it is refused or follows a write that needs the publication") {
        val loot = written("loot", int, 0, "loot = random(1, 1_000_000)")
        val codec = StoredCodec(loot.values.catalog, loot.values.bindings)
        val server = Engine(EngineId("server"))
        val place = codec.wire(engineRun(server).place)

        fun current(run: String) =
            StoredView(mapOf(place to codec.encode(EngineRun(server, run))), mapOf(codec.encode(server) to "known"), 0L, true)
        val view = current("previous")
        val begin = codec.capture(BeginEngineRun(server, "stopped", after = "previous"), view, WriteRun.first(Instant.EPOCH))
        val directory = Files.createTempDirectory("unpublished")

        DurableOutbox(directory.resolve("begin"), 4).use { outbox ->
            outbox.admit(begin.payload)
            codec.predictedUnpublished(view, outbox.predictions()) shouldBe current("stopped").values
            codec.predictedUnpublished(current("newer"), outbox.predictions()) shouldBe current("newer").values
        }
        DurableOutbox(directory.resolve("behind"), 4).use { outbox ->
            outbox.admit(loot.captured().payload)
            outbox.admit(begin.payload)
            codec.predictedUnpublished(view, outbox.predictions()) shouldBe view.values
        }
    }

    test("an outage allows local admission only for previously loaded queries and current owner tokens") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val player = protagonist("player")
        val owner = codec.encode(player)
        val place = codec.wire(playtestContent(player).place)
        val wanted = StoredDemand(setOf(place), setOf(owner))
        val warm = StoredView(emptyMap(), mapOf(owner to "known"), 0L, true, wanted)
        warm.canPredict(wanted) shouldBe true
        warm.copy(demand = StoredDemand()).canPredict(wanted) shouldBe false
        warm.copy(lifetimes = emptyMap()).canPredict(wanted) shouldBe false
        warm.copy(pending = setOf(place)).canPredict(wanted) shouldBe false
        warm.copy(ready = false).canPredict(wanted) shouldBe false
    }

    test("a reset drops old predicted operations even before the old decision arrives") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val player = protagonist("player")
        val owner = codec.encode(player)
        val place = codec.wire(playtestContent(player).place)
        val old = StoredView(emptyMap(), mapOf(owner to "old"), 0L, true)
        val write = SelectPlaytestContent(player, "attempt")
        codec.identities(codec.encode(write)) shouldBe setOf(owner)
        val captured = codec.capture(write, old, WriteRun.first(Instant.EPOCH))
        val submission = StoredSubmission.serializer.fromBytes(captured.payload.toByteString())
        submission.lifetimes.single().owner shouldBe owner
        val directory = Files.createTempDirectory("prediction")
        DurableOutbox(directory.resolve("queue"), 4).use { outbox ->
            outbox.admit(captured.payload)
            codec.predicted(old, outbox.predictions())[place] shouldBe codec.encode(PlaytestContent(player, "attempt"))
            codec.predicted(old.copy(pending = setOf(place)), outbox.predictions()) shouldBe emptyMap()
            val fresh = old.copy(lifetimes = mapOf(owner to "new"))
            codec.predicted(fresh, outbox.predictions()) shouldBe emptyMap()
        }
    }

    test("a drop shows at once: the thing and what it is a key of are gone, and what this server knows points to it is empty") {
        val party = thingType(ResourceId("Party").toSkir())

        fun act(
            id: String,
            changes: Formula,
        ) = saidEntry(id).let { it.copy(value = (it.value as EventEntry<*>).copy(changes = Var.Computed(changes))) }
        val making = "let made = Party(kills = 4)\nlatest = made\nmade.rank = 3\nother = 1"
        val values =
            FormulaPublication(
                act("make", formula(making, "Party", "latest", "rank", "other")),
                act("drop", formula("latest?.drop()", "latest")),
                things("Party", listOf(Parameter("id", Type(IdDefinition.id.use()))), mapOf("kills" to (int to 0))),
                variable<Any?>("latest", party.nullable(), null),
                variable("rank", int, 0, listOf(Parameter("party", Type(party)))),
                variable("other", int, 0),
            ).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val empty = StoredView(emptyMap(), emptyMap(), 0L, true)

        fun call(entry: String) = codec.encode(Changes(entry, ValuePath.serializer.toJsonCode(EventEntryFields.changes.path), emptyMap()))
        DurableOutbox(Files.createTempDirectory("drop").resolve("queue"), 4).use { outbox ->
            outbox.admit(codec.capture(call("make"), empty, guarded = false, WriteRun.first(Instant.EPOCH), values).payload)
            val made = codec.predicted(empty, outbox.predictions(), values)
            made.size shouldBe 4
            // The realm stored what was made, so nothing but the drop is still a prediction.
            val stored = empty.copy(values = made)
            DurableOutbox(Files.createTempDirectory("drop").resolve("after"), 4).use { after ->
                after.admit(codec.capture(call("drop"), stored, guarded = false, WriteRun.first(Instant.EPOCH), values).payload)
                val other = codec.wire(variableValue(ResourceIdentity<Variable<Unit, Any>>(ResourceId("other")), Unit).place)
                codec.predicted(stored, after.predictions(), values) shouldBe mapOf(other to made.getValue(other))
            }
        }
    }

    test("a predicted moment stays the one its write was admitted at, also once the realm decided it") {
        val spent = written("spent", instant, kotlin.time.Instant.fromEpochMilliseconds(0), "spent = now")
        val clock = TestClock()

        @Suppress("UNCHECKED_CAST")
        val binding = spent.values.bindings.bind((spent.values.catalog.resolve(instant) as Resolution.Ready).value) as NativeBinding<Any>
        val admitted = binding.encode(clock.evaluationTime())

        DurableOutbox(Files.createTempDirectory("moment").resolve("queue"), 4, clock = clock).use { outbox ->
            val write = outbox.admit(spent.captured().payload)
            clock += 1.hours
            spent.predicted(outbox) shouldBe admitted
            outbox.decide(write.id, Committed)
            spent.predicted(outbox) shouldBe admitted
        }
    }

    test("a write rolls once: every prediction, a restart and the realm give the same loot, and the next write rolls anew") {
        val loot = written("loot", int, 0, "loot = random(1, 1_000_000)")
        val queue = Files.createTempDirectory("loot").resolve("queue")
        val first =
            DurableOutbox(queue, 4).use { outbox ->
                outbox.admit(loot.captured().payload)
                checkNotNull(loot.predicted(outbox)).also { loot.predicted(outbox) shouldBe it }
            }
        DurableOutbox(queue, 4).use { outbox ->
            loot.predicted(outbox) shouldBe first
            val sent =
                StoredSubmission.serializer.fromBytes(
                    outbox
                        .pending()
                        .single()
                        .payload
                        .toByteString(),
                )
            loot.decided(WriteRun(sent.run, Instant.EPOCH)) shouldBe first
            outbox.admit(loot.captured().payload)
            loot.predicted(outbox) shouldNotBe first
        }
    }
}

/** One variable for everyone and an event whose changes write it, as an engine predicts it. */
private class Written(
    val values: PublishedValues,
    private val codec: StoredCodec,
    private val call: DataValue,
    private val view: StoredView,
    private val place: StoredPlace,
) {
    fun captured() = codec.capture(call, view, guarded = false, WriteRun.first(), values)

    fun predicted(outbox: DurableOutbox): DataValue? = codec.predicted(view, outbox.predictions(), values)[place]

    /** What evaluating the write as [run] leaves, which is all the realm does with it. */
    fun decided(run: WriteRun): DataValue {
        val (written, value) =
            codec
                .probe(call, view, run, values)
                .changes.entries
                .single()
        return values.execution.encode(written.declaration as Declaration.Content, checkNotNull(value))
    }
}

@OptIn(com.typewritermc.authoring.GeneratedSdkApi::class)
private suspend fun <T : Any> written(
    name: String,
    type: TypeUse,
    default: T,
    changes: String,
): Written {
    val alex = protagonist("alex")
    val fixture = saidEntry("start")

    @Suppress("UNCHECKED_CAST")
    val entry = (fixture.value as EventEntry<Said>).copy(changes = Var.Computed(formula(changes, name)))
    val variable =
        variable<T>(name, type, default)
    val publication = FormulaPublication(fixture.copy(value = entry), variable).content()
    val values = publication.values
    val codec = StoredCodec(values.catalog, values.bindings)
    val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), DemandGrace(Duration.ZERO))
    graph.publish(publication)
    val captured = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, alex, Context.EMPTY, graph.reader).changes()
    return Written(
        values,
        codec,
        codec.encode(captured),
        StoredView(emptyMap(), mapOf(codec.encode(alex) to "life"), 0L, true),
        codec.wire(variableValue(ResourceIdentity<Variable<Unit, Any>>(ResourceId(name)), Unit).place),
    )
}

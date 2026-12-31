package com.typewritermc.engine.stored

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.VariableEventEntry
import com.typewritermc.events.StartsOnServer
import com.typewritermc.events.WhenServerOff
import com.typewritermc.events.WhenServerOff.RunOnce
import com.typewritermc.events.WhenServerOff.Skip
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.EndStarts
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.WaitingStart
import com.typewritermc.stored.WaitingStarts
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteEvaluation
import com.typewritermc.stored.waitingStarts
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlin.time.Duration.Companion.days
import kotlin.time.Instant

private val LOBBY = Engine(EngineId("lobby"))
private val SURVIVAL = Engine(EngineId("survival"))

/** The realm that keeps what waits, and the servers that come and go. */
@OptIn(ExperimentalCoroutinesApi::class)
private class Servers(
    private val scope: TestScope,
    server: Engine? = null,
    whenOff: WhenServerOff = Skip,
) {
    private val waiting = MutableStateFlow(WaitingStarts.NONE)
    private val event: StartsOnServer =
        VariableEventEntry<Unit, Int>(
            page = Ref(ResourceId("sequence")),
            name = "restock",
            placement = GraphPlacement(),
            variable = Ref(ResourceId("stock")),
            server = server,
            whenOff = whenOff,
        )
    private var moments = 0

    /** Where the links started, each with why the changes were refused. */
    val started = mutableListOf<Pair<Engine, String?>>()

    /** Whether the next server that takes a start stops before it can start the links. */
    var stopsAfterTaking = false

    /** The event happens once more, a week after the last time. */
    fun happens(refused: String? = null) {
        val start = WaitingStart("moment ${++moments}", ResourceId("restock"), Instant.fromEpochSeconds(0) + 7.days * moments, refused)
        waiting.value = waiting.value.with(start) { true }
        scope.runCurrent()
    }

    /** The event happens [times] times in a row. */
    fun happensAtOnce(times: Int) {
        val at = Instant.fromEpochSeconds(0)
        waiting.value =
            (1..times).fold(waiting.value) { all, _ -> all.with(WaitingStart("burst ${++moments}", ResourceId("restock"), at)) { true } }
        scope.runCurrent()
    }

    /** Starts [engine], which has the event from then on. The result stops it. */
    fun start(engine: Engine): suspend () -> Unit {
        val starts = ServerStarts(engine, waiting, Realm(), InFlightWork()) { event }
        starts.serve(ResourceIdentity<Entry>(ResourceId("restock"))) { started += engine to it.refused }
        val running = scope.backgroundScope.launch { starts.follow() }
        scope.runCurrent()
        return { running.cancelAndJoin() }
    }

    private inner class Realm : Submissions {
        private fun decide(evaluate: WriteEvaluation.() -> com.typewritermc.stored.EvaluatedWrite): Decision {
            val result = WriteEvaluation(mapOf(waitingStarts().place to waiting.value)).evaluate()
            result.changes.values.forEach { waiting.value = it as WaitingStarts }
            return result.refusal ?: Committed
        }

        override suspend fun submit(write: Write): Attempt {
            if (write is EndStarts && stopsAfterTaking) awaitCancellation()
            return decide { evaluate(write) }
        }

        override suspend fun submit(write: GuardedWrite): Decision = decide { evaluate(write) }
    }
}

/** Which server starts the links of what happened to nobody. */
@OptIn(ExperimentalCoroutinesApi::class)
val ServerStartsTest by testSuite {
    test("without a server chosen, one of those that are on starts the links, and says why the changes were refused") {
        runTest {
            val servers = Servers(this)
            servers.start(LOBBY)
            servers.start(SURVIVAL)
            servers.happens()
            servers.started shouldHaveSize 1
            servers.happens(refused = "The shelf is full")
            servers.started.map { it.second } shouldBe listOf(null, "The shelf is full")
        }
    }

    test("everything that happens in a row while a server is on starts the links again") {
        runTest {
            val servers = Servers(this)
            servers.start(LOBBY)
            servers.happensAtOnce(3)
            servers.started shouldHaveSize 3
        }
    }

    test("only the chosen server starts the links, and the others never do so for it") {
        runTest {
            val servers = Servers(this, server = SURVIVAL)
            servers.start(LOBBY)
            servers.happens()
            servers.started.shouldBeEmpty()
            servers.start(SURVIVAL)
            servers.started.shouldBeEmpty()
            servers.happens()
            servers.started shouldBe listOf(SURVIVAL to null)
        }
    }

    test("a chosen server that was off for several moments starts the links once, when that is what the creator chose") {
        runTest {
            val servers = Servers(this, server = SURVIVAL, whenOff = RunOnce)
            servers.start(LOBBY)
            servers.happens()
            servers.happensAtOnce(3)
            servers.started.shouldBeEmpty()
            servers.start(SURVIVAL)
            servers.started shouldBe listOf(SURVIVAL to null)
        }
    }

    test("without a server chosen and with none on, the links are skipped") {
        runTest {
            val servers = Servers(this)
            servers.happens()
            servers.start(LOBBY)
            servers.start(SURVIVAL)
            servers.started.shouldBeEmpty()
        }
    }

    test("without a server chosen and with none on, the first server that starts runs them once, when the creator chose that") {
        runTest {
            val servers = Servers(this, whenOff = RunOnce)
            servers.happensAtOnce(3)
            servers.start(LOBBY)
            servers.start(SURVIVAL)
            servers.started shouldBe listOf(LOBBY to null)
        }
    }

    test("a server that stopped before it started the links does so when it is back, and no server starts them twice") {
        runTest {
            val servers = Servers(this)
            servers.stopsAfterTaking = true
            val stop = servers.start(LOBBY)
            servers.happens()
            stop()
            servers.stopsAfterTaking = false
            servers.start(SURVIVAL)
            servers.started.shouldBeEmpty()

            val stopAgain = servers.start(LOBBY)
            servers.started shouldBe listOf(LOBBY to null)
            stopAgain()
            servers.start(LOBBY)
            servers.started shouldHaveSize 1
        }
    }
}

package com.typewritermc.engine.stored

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.engine.runtime.ManagedRuntimeScope
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.countedIn
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.EngineRun
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Reporter
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Settable
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteEvaluation
import com.typewritermc.stored.engineRun
import com.typewritermc.stored.replace
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.type_catalog.ValuePath
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

private val server = Engine(EngineId("server"))

private data class Level(
    override val engine: Engine,
    val kind: String,
    val level: Int,
) : ServerReport

@OptIn(GeneratedSdkApi::class)
private fun level(kind: String) =
    Settable<Level>(Place(Declaration.Declared(kind), mapOf("engine" to Owner.One(server)), ValuePath(segments = emptyList()))) {
        mapOf("engine" to Owner.One(it.engine))
    }

private class ReportLevel(
    val report: Level,
    private val run: String,
) : GuardedWrite {
    override fun GuardedTransaction.run() = replace(level(report.kind), report, this@ReportLevel.run)
}

/** Reports each value of [levels], until one of them is negative, which is its failure. */
private class Levels(
    private val kind: String,
    private val levels: Flow<Int>,
) : Reporter<Level> {
    override fun reports(engine: Engine): Flow<Level> =
        flow {
            levels.collect {
                check(it >= 0) { "The platform failed" }
                emit(Level(engine, kind, it))
            }
        }

    override fun write(
        report: Level,
        run: String,
    ): GuardedWrite = ReportLevel(report, run)
}

/** A realm in memory, which decides each write by running its transaction over the rows it holds. */
private class MemoryRealm : Submissions {
    private val rows = mutableMapOf<Place, Any?>()
    val lifetime = MutableStateFlow<String?>("first")
    val ready = MutableStateFlow(true)
    val stored = mutableListOf<Level>()

    /** The run that begins after another one looked who reports, and before that one's own begin arrives. */
    var beganMeanwhile: String? = null

    var run: String?
        get() = (rows[engineRun(server).place] as EngineRun?)?.run
        set(value) {
            rows[engineRun(server).place] = value?.let { EngineRun(server, it) }
        }

    override suspend fun submit(write: Write): Attempt = error("A report is always guarded")

    override suspend fun submit(write: GuardedWrite): Decision {
        ready.first { it }
        beganMeanwhile?.let {
            beganMeanwhile = null
            run = it
        }
        val result = WriteEvaluation(rows::get).evaluate(write)
        rows += result.changes
        if (result.refusal == null && write is ReportLevel) stored += write.report
        return result.refusal ?: Committed
    }

    fun levels(kind: String) = stored.filter { it.kind == kind }.map { it.level }

    /** The realm forgets everything about the server and admits it anew. */
    fun readmit() {
        rows.clear()
        lifetime.value = "second"
    }
}

@OptIn(ExperimentalCoroutinesApi::class)
private suspend fun TestScope.reporting(
    realm: MemoryRealm,
    vararg reporters: Reporter<*>,
) {
    activate(reports(realm, "run", *reporters))
}

private fun reports(
    realm: MemoryRealm,
    run: String,
    vararg reporters: Reporter<*>,
) = ServerReports(server, run, ReportRealm(realm.lifetime, realm.ready, realm, currentRun = { realm.run }), reporters.toList())

/** Starts [reports] as an activation of the engine does. Closing the result ends that activation. */
@OptIn(ExperimentalCoroutinesApi::class)
private suspend fun TestScope.activate(reports: ServerReports): ManagedRuntimeScope {
    val activation = ManagedRuntimeScope(backgroundScope, DeploymentFacts())
    with(activation) { reports.register() }
    runCurrent()
    return activation
}

@OptIn(ExperimentalCoroutinesApi::class)
val ServerReportsTest by testSuite {
    test("an engine the realm did not admit yet reports as soon as it is admitted, and again after a new lifetime") {
        runTest {
            val realm = MemoryRealm().apply { lifetime.value = null }
            reporting(realm, Levels("mining", MutableStateFlow(1)))
            realm.stored shouldBe emptyList()

            realm.lifetime.value = "first"
            runCurrent()
            realm.levels("mining") shouldBe listOf(1)

            realm.readmit()
            runCurrent()
            realm.levels("mining") shouldBe listOf(1, 1)
            realm.run shouldBe "run"
        }
    }

    test("a report that is still being made holds up no player, while a reload still waits for it") {
        withContext(Dispatchers.Default) {
            val work = InFlightWork()
            val runtime = work.of(WorkRuntime("engine"))
            val scope = CoroutineScope(Dispatchers.Default.countedIn(runtime, "engine task") + Job())
            val realm = MemoryRealm()
            val making = CompletableDeferred<Unit>()
            val made = CountDownLatch(1)
            val slow =
                object : Reporter<Level> by Levels("mining", flowOf(1)) {
                    override fun write(
                        report: Level,
                        run: String,
                    ): GuardedWrite {
                        making.complete(Unit)
                        check(made.await(10, TimeUnit.SECONDS)) { "The test never let the report go on." }
                        return ReportLevel(report, run)
                    }
                }
            try {
                with(ManagedRuntimeScope(scope, DeploymentFacts())) { reports(realm, "run", slow).register() }
                withTimeout(10.seconds) { making.await() }

                runtime.awaitIdle(setOf(WorkSubject("minecraft", "player")), 1.seconds)
                // A reload waits for all work of its host, whoever it is for. What started the report may still be ending.
                withTimeout(10.seconds) { while (work.count != 1) delay(1.milliseconds) }

                made.countDown()
                withTimeout(10.seconds) { while (work.count > 0) delay(1.milliseconds) }
                realm.levels("mining") shouldBe listOf(1)
            } finally {
                made.countDown()
                scope.cancel()
            }
        }
    }

    test("while the realm is away only the newest report waits") {
        runTest {
            val realm = MemoryRealm()
            val mining = MutableStateFlow(1)
            reporting(realm, Levels("mining", mining))

            realm.ready.value = false
            for (level in 2..5) {
                mining.value = level
                runCurrent()
            }
            realm.levels("mining") shouldBe listOf(1)

            realm.ready.value = true
            runCurrent()
            // The second was already on its way when the others came.
            realm.levels("mining") shouldBe listOf(1, 2, 5)
        }
    }

    test("a run whose begin arrives after a newer run began takes nothing over and reports nothing") {
        runTest {
            val realm =
                MemoryRealm().apply {
                    run = "previous"
                    beganMeanwhile = "newer"
                }
            val mining = MutableStateFlow(1)
            reporting(realm, Levels("mining", mining))

            mining.value = 2
            runCurrent()

            realm.run shouldBe "newer"
            realm.levels("mining") shouldBe emptyList()
        }
    }

    test("a run that starts later takes over from the run it finds, also when it ran before") {
        runTest {
            val realm = MemoryRealm()
            val first = reports(realm, "first", Levels("mining", MutableStateFlow(1)))
            activate(first).close()
            activate(reports(realm, "second", Levels("mining", MutableStateFlow(2)))).close()
            realm.run shouldBe "second"

            // The second deployment failed, so the host resumes the first.
            activate(first)

            realm.run shouldBe "first"
            realm.levels("mining") shouldBe listOf(1, 2, 1)
        }
    }

    test("a run that sees its lifetime again begins again, unless a newer run began since") {
        runTest {
            val realm = MemoryRealm().apply { run = "previous" }
            reporting(realm, Levels("mining", MutableStateFlow(1)))

            realm.lifetime.value = null
            runCurrent()
            realm.lifetime.value = "first"
            runCurrent()
            realm.run shouldBe "run"
            realm.levels("mining") shouldBe listOf(1, 1)

            realm.lifetime.value = null
            runCurrent()
            realm.run = "newer"
            realm.lifetime.value = "first"
            runCurrent()
            realm.run shouldBe "newer"
            realm.levels("mining") shouldBe listOf(1, 1)
        }
    }

    test("a new lifetime in which another run began first is left to that run") {
        runTest {
            val realm = MemoryRealm()
            reporting(realm, Levels("mining", MutableStateFlow(1)))

            realm.readmit()
            realm.run = "newer"
            runCurrent()

            realm.run shouldBe "newer"
            realm.levels("mining") shouldBe listOf(1)
        }
    }

    test("a run that another one replaced stops reporting and takes nothing back") {
        runTest {
            val realm = MemoryRealm()
            val mining = MutableStateFlow(1)
            reporting(realm, Levels("mining", mining))

            realm.run = "newer"
            mining.value = 2
            runCurrent()
            realm.run shouldBe "newer"

            // Even with its own run back, the reporter has ended.
            realm.run = "run"
            mining.value = 3
            runCurrent()
            realm.levels("mining") shouldBe listOf(1)
        }
    }

    test("a reporter that fails leaves the reports of the others") {
        runTest {
            val realm = MemoryRealm()
            val fishing = MutableStateFlow(1)
            reporting(realm, Levels("mining", MutableStateFlow(-1)), Levels("fishing", fishing))

            fishing.value = 2
            runCurrent()

            realm.levels("mining") shouldBe emptyList()
            realm.levels("fishing") shouldBe listOf(1, 2)
        }
    }
}

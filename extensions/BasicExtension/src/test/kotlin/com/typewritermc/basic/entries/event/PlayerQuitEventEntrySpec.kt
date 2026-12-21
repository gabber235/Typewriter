package com.typewritermc.basic.entries.event

import com.typewritermc.core.entries.Query
import com.typewritermc.core.entries.Ref
import com.typewritermc.core.interaction.Interaction
import com.typewritermc.core.interaction.InteractionContext
import com.typewritermc.core.interaction.context
import com.typewritermc.core.utils.ok
import com.typewritermc.core.utils.switchContext
import com.typewritermc.engine.paper.TypewriterPaperPlugin
import com.typewritermc.engine.paper.entry.Criteria
import com.typewritermc.engine.paper.entry.Modifier
import com.typewritermc.engine.paper.entry.TriggerableEntry
import com.typewritermc.engine.paper.entry.action.ActionHandler
import com.typewritermc.engine.paper.entry.entries.ActionEntry
import com.typewritermc.engine.paper.entry.entries.ActionTrigger
import com.typewritermc.engine.paper.entry.entries.Event
import com.typewritermc.engine.paper.entry.entries.EventTrigger
import com.typewritermc.engine.paper.entry.entries.InteractionEndTrigger
import com.typewritermc.engine.paper.entry.triggerFor
import com.typewritermc.engine.paper.interaction.InteractionTriggerHandler
import com.typewritermc.engine.paper.interaction.PlayerSessionManager
import com.typewritermc.engine.paper.interaction.TriggerContinuation
import com.typewritermc.engine.paper.interaction.TriggerHandler
import com.typewritermc.engine.paper.utils.Sync
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.future.await
import kotlinx.coroutines.launch
import net.kyori.adventure.text.Component
import org.bukkit.ServerTickManager
import org.bukkit.entity.Player
import org.bukkit.event.player.PlayerJoinEvent
import org.bukkit.event.player.PlayerQuitEvent
import org.bukkit.plugin.Plugin
import org.bukkit.plugin.java.JavaPlugin
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.core.qualifier.named
import org.koin.dsl.bind
import org.koin.dsl.module
import org.mockbukkit.mockbukkit.MockBukkit
import org.mockbukkit.mockbukkit.ServerMock
import java.time.Duration
import java.util.UUID
import java.util.concurrent.CompletableFuture
import java.util.concurrent.CountDownLatch
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.logging.Logger

/** The Paper watchdog reports a freeze after 10 seconds. */
private const val LONGEST_ALLOWED_FREEZE_SECONDS = 5L

/** [ServerMock] does not implement the tick manager, which the session ticker reads the tick rate from. */
private class TickingServerMock : ServerMock() {
    private val tickManager = mockk<ServerTickManager> { every { tickRate } returns 20f }

    override fun getServerTickManager(): ServerTickManager = tickManager
}

private class RecordingActionEntry : ActionEntry {
    override val id: String = "recording_action"
    override val name: String = id
    override val criteria: List<Criteria> = emptyList()
    override val modifiers: List<Modifier> = emptyList()
    override val triggers: List<Ref<TriggerableEntry>> = emptyList()

    @Volatile
    var executedOn: Thread? = null
    var alsoTriggers: EventTrigger? = null

    override fun ActionTrigger.execute() {
        disableAutomaticModifiers()
        executedOn = Thread.currentThread()
        alsoTriggers?.let { listOf(it).triggerFor(player) }
    }
}

/**
 * Suspends in its teardown, like a camera cinematic does while it restores the player, and can
 * suspend in its initialization, like a lock interaction bound does while it teleports the player.
 */
private class SuspendingInteraction(
    private val untilInitialized: suspend () -> Unit = {},
    private val untilTornDown: suspend () -> Unit,
) : Interaction {
    val initialized = CountDownLatch(1)
    val tearingDown = CountDownLatch(1)

    @Volatile
    var tornDownBeforeInitialized = false

    override val priority: Int = 0
    override val context: InteractionContext = context()

    override suspend fun initialize(): Result<Unit> {
        untilInitialized()
        initialized.countDown()
        return ok(Unit)
    }

    override suspend fun tick(deltaTime: Duration) {}

    override suspend fun teardown() {
        if (initialized.count > 0) tornDownBeforeInitialized = true
        tearingDown.countDown()
        untilTornDown()
    }
}

private class StartTrigger(val interaction: Interaction) : EventTrigger {
    override val id: String = "start"
}

private class StartHandler : TriggerHandler {
    override suspend fun trigger(event: Event, currentInteraction: Interaction?): TriggerContinuation {
        val trigger = event.triggers.filterIsInstance<StartTrigger>().firstOrNull()
            ?: return TriggerContinuation.Nothing
        return TriggerContinuation.StartInteraction(trigger.interaction)
    }
}

class PlayerQuitEventEntrySpec : FunSpec({
    lateinit var serverThread: Thread
    lateinit var serverExecutor: ExecutorService
    lateinit var server: ServerMock
    lateinit var sessions: PlayerSessionManager
    lateinit var player: Player
    lateinit var action: RecordingActionEntry

    fun <T> onServerThread(block: () -> T): T = serverExecutor.submit(block).get(10, TimeUnit.SECONDS)

    beforeSpec {
        serverExecutor = Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "Server thread").apply { isDaemon = true }.also { serverThread = it }
        }
        server = onServerThread { MockBukkit.mock(TickingServerMock()) }

        val plugin = mockk<TypewriterPaperPlugin>(relaxed = true)
        every { plugin.isEnabled } returns true
        every { plugin.server } returns server
        every { plugin.logger } returns Logger.getLogger("Typewriter")
        every { plugin.name } returns "Typewriter"

        sessions = PlayerSessionManager()
        startKoin {
            modules(module {
                single<JavaPlugin> { plugin } bind Plugin::class
                factory<Boolean>(named("isEnabled")) { true }
                single { sessions }
                single { ActionHandler() } bind TriggerHandler::class
                single { InteractionTriggerHandler() } bind TriggerHandler::class
                single { StartHandler() } bind TriggerHandler::class
            })
        }
    }

    afterSpec {
        stopKoin()
        onServerThread { MockBukkit.unmock() }
        serverExecutor.shutdownNow()
    }

    beforeTest {
        player = mockk(relaxed = true)
        every { player.uniqueId } returns UUID.randomUUID()
        action = RecordingActionEntry()
        onServerThread { sessions.onPlayerJoin(PlayerJoinEvent(player, Component.empty())) }
    }

    fun CountDownLatch.awaitSetup() = check(await(2, TimeUnit.SECONDS)) { "The interaction never got this far" }

    fun start(interaction: SuspendingInteraction) {
        StartTrigger(interaction).triggerFor(player, context())
        interaction.initialized.awaitSetup()
    }

    /**
     * Runs [beforeQuit] and the quit handlers as one task on the server thread.
     *
     * @return false if the task was still running after [LONGEST_ALLOWED_FREEZE_SECONDS].
     */
    fun quit(beforeQuit: () -> Unit = {}): Boolean {
        val entry = PlayerQuitEventEntry(
            id = "quit",
            triggers = listOf(Ref(action.id, TriggerableEntry::class, action)),
        )
        val query = mockk<Query<PlayerQuitEventEntry>>()
        every { query.find() } returns sequenceOf(entry)
        val event = PlayerQuitEvent(player, Component.empty(), PlayerQuitEvent.QuitReason.KICKED)

        val quitting = serverExecutor.submit {
            beforeQuit()
            onQuit(event, query)
            sessions.onPlayerQuit(event)
        }
        return try {
            quitting.get(LONGEST_ALLOWED_FREEZE_SECONDS, TimeUnit.SECONDS)
            true
        } catch (_: TimeoutException) {
            quitting.cancel(true)
            false
        }
    }

    fun tickUntil(condition: () -> Boolean) {
        repeat(100) {
            if (condition()) return
            onServerThread { server.scheduler.performOneTick() }
            Thread.sleep(10)
        }
        error("Still waiting after 100 ticks")
    }

    test("quit triggers run on the server thread before the player is saved") {
        quit() shouldBe true
        action.executedOn shouldBe serverThread
    }

    test("a quit handler that fails reports it to the listener") {
        val query = mockk<Query<PlayerQuitEventEntry>>()
        every { query.find() } throws IllegalStateException("lookup failed")
        val event = PlayerQuitEvent(player, Component.empty(), PlayerQuitEvent.QuitReason.KICKED)

        val thrown = onServerThread { runCatching { onQuit(event, query) }.exceptionOrNull() }

        thrown?.message shouldBe "lookup failed"
    }

    test("quitting with more server thread work queued than the timeout allows does not freeze the server") {
        val interaction = SuspendingInteraction { Dispatchers.Sync.switchContext {} }
        start(interaction)
        val backlog = List(60) { CoroutineScope(Dispatchers.Sync).launch { Thread.sleep(100) } }

        val handled = quit {
            InteractionEndTrigger.triggerFor(player, context())
            interaction.tearingDown.awaitSetup()
        }
        backlog.forEach { it.cancel() }
        tickUntil { backlog.all { it.isCompleted } }

        handled shouldBe true
    }

    test("quitting while an ending interaction waits for the server thread does not freeze the server") {
        val interaction = SuspendingInteraction { Dispatchers.Sync.switchContext {} }
        start(interaction)

        val handled = quit {
            InteractionEndTrigger.triggerFor(player, context())
            interaction.tearingDown.awaitSetup()
        }

        handled shouldBe true
        action.executedOn shouldBe serverThread
    }

    test("quit triggers held up by a teleport finish late and leave no interaction behind") {
        val teleport = CompletableFuture<Boolean>()
        val interaction = SuspendingInteraction { teleport.await() }
        start(interaction)

        val late = SuspendingInteraction {}
        action.alsoTriggers = StartTrigger(late)

        val handled = quit {
            InteractionEndTrigger.triggerFor(player, context())
            interaction.tearingDown.awaitSetup()
        }

        handled shouldBe true
        tickUntil { late.tearingDown.count == 0L }
        action.executedOn shouldBe serverThread
        late.initialized.count shouldBe 0L
    }

    test("an interaction a late quit trigger is still starting is torn down once it has started") {
        val teleport = CompletableFuture<Boolean>()
        val late = SuspendingInteraction(untilInitialized = { teleport.await() }) {}
        action.alsoTriggers = StartTrigger(late)

        quit() shouldBe true
        Thread.sleep(500)
        teleport.complete(true)

        tickUntil { late.tearingDown.count == 0L }
        late.tornDownBeforeInitialized shouldBe false
    }

    test("quit triggers that end an interaction waiting for a teleport do not freeze the server") {
        val teleport = CompletableFuture<Boolean>()
        val interaction = SuspendingInteraction { teleport.await() }
        start(interaction)
        action.alsoTriggers = InteractionEndTrigger

        val handled = quit()
        teleport.complete(true)

        handled shouldBe true
    }
})

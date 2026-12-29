package com.typewritermc.engine.audiences

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.live.Beats
import com.typewritermc.engine.live.VigorShape
import com.typewritermc.engine.live.VigorWriter
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.links
import com.typewritermc.events.EnginePart
import com.typewritermc.formula.Var
import com.typewritermc.stored.AddedEventShape
import com.typewritermc.stored.RemovedEventShape
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runInterruptible
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import kotlin.time.Duration.Companion.seconds

internal fun audience(
    id: String,
    criterion: String,
    vararg children: String,
    names: Array<String> = emptyArray(),
    page: String = "manifest",
): PublishedResource =
    PublishedResource(
        id,
        FormulaAudienceEntryDefinition.id.use(),
        FormulaAudienceEntry(
            page = Ref(ResourceId(page)),
            name = id,
            placement = GraphPlacement(),
            children = children.mapTo(linkedSetOf()) { Ref(ResourceId(it)) },
            criterion = Var.Computed(formula(criterion, *names)),
        ),
    )

internal fun reaction(fireOnJoin: Boolean): PublishedResource =
    PublishedResource(
        "reaction",
        TriggerAudienceEntryDefinition.id.use(),
        TriggerAudienceEntry(
            page = Ref(ResourceId("manifest")),
            name = "reaction",
            placement = GraphPlacement(),
            onEnter = links(listOf("entered")),
            onExit = links(listOf("left")),
            fireOnJoin = fireOnJoin,
        ),
    )

/** What an engine with audiences over a vigor has. */
internal fun audienceParts(
    beats: Beats,
    writer: VigorWriter,
    reached: StepsReached,
): Array<EnginePart> =
    arrayOf(
        beats,
        writer,
        VigorShape(),
        InAudienceLiveShape(),
        AudienceMembership(),
        MayEnterLiveShape(),
        AudiencePlaces(),
        AddedInAudience_enterHandler(),
        RemovedInAudience_leaveHandler(),
        AddedEventShape(),
        RemovedEventShape(),
        reached.handler,
    )

/** Ends a tick on a thread of its own and fails when that thread is held up. */
internal suspend fun EventHarness.tickEndsSoon() = soon { chains.tickEnds() }

internal suspend fun <T> soon(run: () -> T): T = withContext(Dispatchers.IO) { withTimeout(2.seconds) { runInterruptible { run() } } }

/** Holds every formula that reads a vigor while [hold] was called and [release] was not. */
internal class Gate {
    private val open = AtomicReference(CountDownLatch(0))
    private val waiting = AtomicReference(CountDownLatch(0))
    private val passed = AtomicInteger()

    /** How often a formula asked to pass. */
    val passes: Int get() = passed.get()

    @Volatile
    private var takes = 0L

    /** From now on every formula that reads a vigor takes [millis] longer. */
    fun everyPassTakes(millis: Long) {
        takes = millis
    }

    fun pass() {
        passed.incrementAndGet()
        waiting.get().countDown()
        check(open.get().await(5, TimeUnit.SECONDS)) { "The test never released the gate." }
        if (takes > 0) Thread.sleep(takes)
    }

    fun hold() {
        waiting.set(CountDownLatch(1))
        open.set(CountDownLatch(1))
    }

    fun release() = open.get().countDown()

    /** Waits until a formula is held. */
    suspend fun reached() = soon { check(waiting.get().await(1, TimeUnit.SECONDS)) { "No formula ran." } }
}

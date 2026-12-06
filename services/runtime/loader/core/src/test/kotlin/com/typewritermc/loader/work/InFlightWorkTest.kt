package com.typewritermc.loader.work

import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.RuntimeWork
import com.typewritermc.loader.api.work.WorkItem
import com.typewritermc.loader.api.work.WorkKind
import com.typewritermc.loader.api.work.WorkObserver
import com.typewritermc.loader.api.work.WorkRuntime
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/** A count of zero tells whoever drains the host's work that every item ended and every observer heard it. */
val InFlightWorkTest by testSuite {
    test("an item names its kind, so a report tells running, parked and stimulus work apart") {
        val work = InFlightWork()

        work.begin("chain join", null).toString() shouldBe "chain join for every subject (running)"
        work.begin("chain join", null, WorkKind.Parked).toString() shouldBe "chain join for every subject (parked)"
        work.begin("content apply", null, WorkKind.Stimulus).toString() shouldBe "content apply for every subject (stimulus)"
    }

    test("an observer hears an item's end while the item still counts") {
        val work = InFlightWork()
        var countAtEnd = -1
        work.observe(
            object : WorkObserver {
                override fun began(item: WorkItem) = Unit

                override fun ended(
                    item: WorkItem,
                    failure: Throwable?,
                ) {
                    countAtEnd = work.count
                }
            },
        )

        work.begin("engine task join", null).end()

        countAtEnd shouldBe 1
        work.count shouldBe 0
    }

    test("an observer that throws on an end still lets the item stop counting") {
        val work = InFlightWork()
        work.observe(
            object : WorkObserver {
                override fun began(item: WorkItem) = Unit

                override fun ended(
                    item: WorkItem,
                    failure: Throwable?,
                ): Unit = throw IllegalStateException("observer broke")
            },
        )
        val item = work.begin("engine task join", null)

        shouldThrow<IllegalStateException> { item.end() }

        work.count shouldBe 0
    }

    test("a runtime's work names its runtime, and only the host lists and counts it, beside the host's own work") {
        val work = InFlightWork()
        val engine = WorkRuntime("primary engine")
        val engineWork: RuntimeWork = work.of(engine)

        engineWork.begin("engine task join", null)
        work.begin("kv get sessions alex", null)

        work.items.map { it.name to it.runtime }.toSet() shouldBe setOf("engine task join" to engine, "kv get sessions alex" to null)
        work.count shouldBe 2
    }

    test("parked work stays in flight until it ends, and its observers know it waits rather than runs") {
        val work = InFlightWork()
        val heard = mutableListOf<Pair<String, WorkKind>>()
        work.observe(
            object : WorkObserver {
                override fun began(item: WorkItem) {
                    heard += item.name to item.kind
                }

                override fun ended(
                    item: WorkItem,
                    failure: Throwable?,
                ) = Unit
            },
        )

        val parked = work.begin("chain greet", null, WorkKind.Parked)
        work.begin("engine task chain greet", null)

        heard shouldBe listOf("chain greet" to WorkKind.Parked, "engine task chain greet" to WorkKind.Running)
        work.count shouldBe 2
        parked.end()
        work.count shouldBe 1
    }

    test("the items can be listed while other threads begin and end work") {
        val work = InFlightWork()
        val stop = AtomicBoolean(false)
        val churn = thread { while (!stop.get()) work.begin("engine task churn", null).end() }
        try {
            repeat(200_000) { work.items }
        } finally {
            stop.set(true)
            churn.join()
        }
        work.items shouldBe emptyList()
    }
}

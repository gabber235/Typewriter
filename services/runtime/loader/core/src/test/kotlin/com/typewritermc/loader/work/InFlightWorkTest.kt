package com.typewritermc.loader.work

import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.RuntimeWork
import com.typewritermc.loader.api.work.WorkRuntime
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlin.concurrent.thread

/** The host's work in flight names each item's runtime, so a drain picks a runtime's items and the gauge counts them all. */
val InFlightWorkTest by testSuite {
    test("a runtime's work names its runtime, and only the host lists and counts it, beside the host's own work") {
        val work = InFlightWork()
        val engine = WorkRuntime("primary engine")
        val engineWork: RuntimeWork = work.of(engine)

        engineWork.begin("engine task join", null)
        work.begin("kv get sessions alex", null)

        work.items.map { it.name to it.runtime }.toSet() shouldBe setOf("engine task join" to engine, "kv get sessions alex" to null)
        work.count shouldBe 2
    }

    test("an item ended twice stops counting once, so a drain never waits on it") {
        val work = InFlightWork()
        val item = work.begin("engine task join", null)
        work.begin("kv get sessions alex", null)

        item.end()
        item.end()

        work.count shouldBe 1
    }

    test("listing the work while its only item ends on another thread never fails") {
        val work = InFlightWork()
        val churn =
            thread {
                repeat(200_000) { work.begin("engine task join", null).end() }
            }

        while (churn.isAlive) work.items

        churn.join()
        work.count shouldBe 0
    }
}

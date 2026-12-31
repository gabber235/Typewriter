package com.typewritermc.realm.edit

import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.EventProjection
import com.typewritermc.services.libs.telemetry.MainAttributes
import com.typewritermc.services.libs.telemetry.MainSpanScope
import com.typewritermc.services.libs.telemetry.TelemetryEventAttributes
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.time.Duration.Companion.milliseconds

val SlowWarningTest by testSuite {
    test("a call that outlasts its limit is told while it runs") {
        val scope = WarnedScope()

        logWhenSlow(scope, after = 1.milliseconds, { "a commit" }) { scope.isWarnedWithin(seconds = 30) } shouldBe true
    }

    // The span closes right after the call, and writing to a closed one throws where nobody catches it.
    test("a call that ends while its warning is being written gets none afterwards") {
        val scope = WarnedScope()
        val writing = CountDownLatch(1)
        val ended = CountDownLatch(1)
        val message = {
            writing.countDown()
            ended.await()
            "a commit"
        }

        logWhenSlow(scope, after = 1.milliseconds, message) { writing.await() }
        ended.countDown()

        scope.isWarnedWithin(seconds = 1) shouldBe false
    }
}

private class WarnedScope : MainSpanScope {
    private val warned = CountDownLatch(1)

    fun isWarnedWithin(seconds: Long): Boolean = warned.await(seconds, TimeUnit.SECONDS)

    override fun event(
        name: String,
        projection: EventProjection,
        block: TelemetryEventAttributes.() -> Unit,
    ) = warned.countDown()

    override fun annotate(block: MainAttributes.() -> Unit) = Unit

    override fun recordDegraded(
        slug: ErrorSlug,
        cause: Throwable,
    ) = Unit
}

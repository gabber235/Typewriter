package com.typewritermc.playtest.plugin

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import java.util.concurrent.CompletableFuture
import java.util.concurrent.CompletionException

val WipeCompletionTest by testSuite {
    test("a wipe completes only after all registered reset work and refuses late work") {
        val wipe = WipeCompletion()
        val first = CompletableFuture<Void>()
        val second = CompletableFuture<Void>()
        wipe.await(first)
        wipe.await(second)
        val done = wipe.finish()
        first.complete(null)
        done.isDone shouldBe false
        second.complete(null)
        done.isDone shouldBe true
        shouldThrow<IllegalStateException> { wipe.await(CompletableFuture.completedFuture(null)) }
    }

    test("a refused reset prevents a successful wipe acknowledgement") {
        val wipe = WipeCompletion()
        val failed = CompletableFuture<Void>()
        wipe.await(failed)
        val done = wipe.finish()
        val problem = IllegalStateException("Stored reset was refused")
        failed.completeExceptionally(problem)
        shouldThrow<CompletionException> { done.join() }.cause shouldBe problem
    }
}

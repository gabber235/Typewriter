package com.typewritermc.stored

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.withContext

val SubmissionTest by testSuite {
    test("an ordinary attempt may continue locally but ensure and guarded calls wait") {
        val answer = CompletableDeferred<Decision>()
        val pending = Local(answer)
        val ordinary =
            object : Write {
                override fun WriteContext.run() = Unit
            }
        val guarded =
            object : GuardedWrite {
                override fun GuardedTransaction.run() = Unit
            }
        val submissions =
            object : Submissions {
                override suspend fun submit(write: Write): Attempt = pending

                override suspend fun submit(write: GuardedWrite): Decision = pending.await()
            }
        withContext(submissions) {
            val attempt = ordinary.attempt()
            attempt shouldBe pending
            val ensured = async(start = CoroutineStart.UNDISPATCHED) { ordinary.ensure() }
            val spend = async(start = CoroutineStart.UNDISPATCHED) { guarded.attempt() }
            ensured.isCompleted shouldBe false
            spend.isCompleted shouldBe false
            answer.complete(Refused("Reset"))
            attempt.await() shouldBe Refused("Reset")
            ensured.await() shouldBe Refused("Reset")
            spend.await() shouldBe Refused("Reset")
        }
    }
}

package com.typewritermc.testing.routes

import com.typewritermc.events.Rule
import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.Due
import com.typewritermc.stored.Elapsed
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Key
import com.typewritermc.stored.Stored
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.WriteContext
import com.typewritermc.types.TypewriterType
import kotlin.time.Duration
import kotlin.time.Instant

/** Work that pays [player] when it is finished, and starts once more at [again]. */
@TypewriterType(id = "a0000000000000000000000000000947")
data class FixtureJob(
    @Key val player: Protagonist,
    val pay: Int,
    override val at: Instant,
    val again: Instant? = null,
) : Due

@TypewriterType(id = "a0000000000000000000000000000948")
data class FixtureEarnings(
    @Key val player: Protagonist,
    val total: Int,
) : Stored

/** A mark that only ends. */
@TypewriterType(id = "a0000000000000000000000000000949")
data class FixtureGlow(
    @Key val player: Protagonist,
    override val at: Instant,
) : Due

@Transaction
context(tx: WriteContext)
fun startJob(job: FixtureJob) = tx.set(fixtureJob(job.player), job)

@Transaction
context(tx: WriteContext)
fun stopJob(player: Protagonist) = tx.clear(fixtureJob(player))

@Transaction
context(tx: WriteContext)
fun glow(
    player: Protagonist,
    lasting: Duration,
) = tx.set(fixtureGlow(player), FixtureGlow(player, tx.now + lasting))

@Transaction
context(tx: GuardedTransaction)
fun finishJob(job: FixtureJob) {
    tx.require(job.pay >= 0, "Nobody pays to work")
    val earnings = fixtureEarnings(job.player)
    tx.set(earnings, FixtureEarnings(job.player, (tx.read(earnings)?.total ?: 0) + job.pay))
    job.again?.let { tx.set(fixtureJob(job.player), job.copy(at = it, again = null)) }
}

@Rule
suspend fun Elapsed<FixtureJob>.finish(): GuardedWrite = FinishJob(due)

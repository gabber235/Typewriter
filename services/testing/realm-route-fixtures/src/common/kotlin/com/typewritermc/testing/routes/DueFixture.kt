package com.typewritermc.testing.routes

import com.typewritermc.events.Rule
import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.Added
import com.typewritermc.stored.Due
import com.typewritermc.stored.Elapsed
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Key
import com.typewritermc.stored.Stored
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.Write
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

@TypewriterType(id = "a0000000000000000000000000000950")
data class FixtureWallet(
    @Key val player: Protagonist,
    val coins: Int,
) : Stored

/** A wage that can only be paid into a [FixtureWallet]. A wage of nothing is over without a payment. */
@TypewriterType(id = "a0000000000000000000000000000951")
data class FixtureWage(
    @Key val player: Protagonist,
    val coins: Int,
    override val at: Instant,
) : Due

@Transaction
context(tx: WriteContext)
fun promiseWage(wage: FixtureWage) = tx.set(fixtureWage(wage.player), wage)

@Transaction
context(tx: WriteContext)
fun fillWallet(
    player: Protagonist,
    coins: Int,
) {
    val wallet = fixtureWallet(player)
    tx.set(wallet, FixtureWallet(player, (tx.read(wallet)?.coins ?: 0) + coins))
}

/** Signing on gives one coin to whoever has a wallet by then. */
@Rule
suspend fun Added<FixtureWage>.signOn(wallet: FixtureWallet): Write = FillWallet(wallet.player, 1)

@Rule
suspend fun Elapsed<FixtureWage>.payInto(wallet: FixtureWallet): Write? = if (due.coins == 0) null else FillWallet(wallet.player, due.coins)

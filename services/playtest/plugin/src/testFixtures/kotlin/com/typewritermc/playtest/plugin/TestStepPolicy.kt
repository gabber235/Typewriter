package com.typewritermc.playtest.plugin

import java.util.UUID

/**
 * A step policy wired only with what a test looks at: each granted tick runs [grantTick], [clock] is its wall clock,
 * work counts in [work], [reportStalled] hears each stalled client, [connected] says whose connection is open and
 * barriers go to [barrier]. No tick is pending, every client has sent everything, and main thread tasks run at once.
 */
internal fun stepPolicy(
    grantTick: () -> Unit,
    clock: () -> Long = { 0L },
    work: WorkLedger = WorkLedger(ManualWatch()),
    reportStalled: (UUID) -> Unit = {},
    connected: (UUID) -> Boolean = { true },
    barrier: (UUID, Int) -> Unit = { _, _ -> },
) = StepPolicy(
    { false },
    grantTick,
    barrier,
    { true },
    { it.run() },
    work,
    {},
    Acks { clock() },
    { reportStalled(it.player()) },
    connected,
    { clock() },
)

/**
 * A step policy over a fresh [work] ledger on a Paper whose every granted tick runs and ends at once, starting after
 * tick [from]; [hung] holds every hang the ledger reports and [tick] is the tick that ended last.
 */
internal class InstantTicks(
    from: Int,
) {
    val hung = mutableListOf<WorkLedger.Hung>()
    val work = WorkLedger(ManualWatch()).apply { reportHungTo(hung::add) }
    var tick = from
        private set
    val policy: StepPolicy

    init {
        policy =
            stepPolicy({
                tick++
                policy.tickEnded(tick)
                work.tickEnded(tick)
            }, work = work)
        policy.tickEnded(tick)
        work.tickEnded(tick)
    }
}

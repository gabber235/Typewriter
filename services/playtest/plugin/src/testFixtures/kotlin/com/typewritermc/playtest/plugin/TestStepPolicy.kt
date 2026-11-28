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

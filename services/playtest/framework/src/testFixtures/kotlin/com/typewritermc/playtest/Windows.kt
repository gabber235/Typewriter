package com.typewritermc.playtest

/**
 * The window of [checks] and [nevers], counting each player's records after its anchor in [anchors]: by
 * default every checked player's anchor is record 5.
 */
internal fun window(
    checks: List<Check>,
    nevers: List<Check> = listOf(),
    anchors: Map<GamePlayer, Long> = (checks + nevers).associate { it.player to 5L },
): Window = Window(anchors, WindowChecks(checks = checks, nevers = nevers))

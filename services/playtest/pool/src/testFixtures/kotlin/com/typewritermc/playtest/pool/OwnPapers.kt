package com.typewritermc.playtest.pool

/** The own Paper [name] of attempt 1, booted and ready, and every one of [players] stepped with it once, so the attempt runs. */
internal fun runningOwnPaper(
    name: String = "paper-gv-1",
    players: Set<String> = setOf("gv-1"),
): OwnPaper =
    OwnPaper(name, players).apply {
        claim(1)
        connected()
        paperReady()
        players.forEach(::joined)
        players.forEach(::ready)
    }

/** This running Paper, killed for restart request 7 and booting again; its plugin has not connected yet. */
internal fun OwnPaper.bootingAgain(): OwnPaper =
    apply {
        restart(7)
        exited(137)
    }

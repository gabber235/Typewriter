package com.typewritermc.playtest.typewriter;

import java.util.Set;
import java.util.UUID;

/** Where the bridge counts the work it hears of: on a game Paper, the framework's PlayerWork. */
interface WorkCounter {
    /**
     * The work [name] of [players], or of no player in particular when [players] is null, begins now and
     * counts until it ends, as [kind].
     */
    Counted begin(Set<UUID> players, String name, Kind kind);

    /** How a piece of counted work holds ticks. */
    enum Kind {
        /** Runs now and holds the next tick until it ends or its 1 s deadline passes. */
        RUNNING,
        /** Waits for its tick's end: it holds no tick, yet keeps its players from being quiet. */
        PARKED,
        /** A stimulus, such as a content apply or a content notice, applied by the engine later: it holds ticks up to its own 10 s. */
        STIMULUS
    }

    /** One piece of counted work. */
    interface Counted {
        /** The work is done. */
        void end();

        /** The work ended without its effect because of [cause]. */
        void failed(Throwable cause);
    }
}

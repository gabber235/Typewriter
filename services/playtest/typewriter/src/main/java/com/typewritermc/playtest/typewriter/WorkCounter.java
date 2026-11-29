package com.typewritermc.playtest.typewriter;

import java.util.Set;
import java.util.UUID;

/** Where the bridge counts the work it hears of: on a game Paper, the framework's PlayerWork. */
interface WorkCounter {
    /**
     * The work [name] of [players], or of no player in particular when [players] is null, begins now and
     * counts until it ends.
     */
    Counted begin(Set<UUID> players, String name);

    /** One piece of counted work. */
    interface Counted {
        /** The work is done. */
        void end();

        /** The work ended without its effect because of [cause]. */
        void failed(Throwable cause);
    }
}

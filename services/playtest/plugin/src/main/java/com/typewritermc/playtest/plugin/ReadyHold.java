package com.typewritermc.playtest.plugin;

import java.util.function.Consumer;

/**
 * Something a plugin brings up before players may use this Paper, such as the runtime it hosts: on a Paper
 * the game pool runs, no player joins until every hold is released and no counted work is open, so an
 * attempt never shares a tick with the Paper's own start. A hold still taken when the Paper's readiness
 * limit runs out is named in the report that the Paper was not ready.
 *
 * <p>Take holds in {@code onEnable}, before the server's first tick, and release each once what it waits
 * for is up. Any thread may take and release a hold.
 */
public final class ReadyHold {
    private final String awaited;
    private final Consumer<ReadyHold> released;

    ReadyHold(String awaited, Consumer<ReadyHold> released) {
        this.awaited = awaited;
        this.released = released;
    }

    /** This Paper waits for [awaited], such as "Typewriter's first rollout to reach active", until {@link #release}. */
    public static ReadyHold take(String awaited) {
        return Readiness.PAPER.hold(awaited);
    }

    /** What is up is up; releasing again does nothing. */
    public void release() {
        released.accept(this);
    }

    String awaited() {
        return awaited;
    }
}

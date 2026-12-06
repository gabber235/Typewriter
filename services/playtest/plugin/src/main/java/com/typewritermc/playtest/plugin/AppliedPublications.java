package com.typewritermc.playtest.plugin;

import java.util.function.Consumer;

/**
 * What the Typewriter engine on this Paper runs, for the game pool: the engine reports each publication
 * it applies to {@link #PAPER} with {@link #applied}, and the pool hears it, so an attempt that wrote
 * content knows when that content runs here. A report made before the pool connection exists is sent
 * once it does. Any thread may report.
 */
public final class AppliedPublications {
    /** This Paper's reports. */
    public static final AppliedPublications PAPER = new AppliedPublications();

    private Consumer<String> pool;
    private String latest;

    AppliedPublications() {}

    /** The Typewriter engine on this Paper runs {@code publication} now. */
    public synchronized void applied(String publication) {
        latest = publication;
        PlayerWork.LEDGER.note("applied publication " + publication, null);
        if (pool != null) pool.accept(publication);
    }

    /** Sends every later report to {@code to}, and the latest one at once when there is one. */
    synchronized void sendTo(Consumer<String> to) {
        pool = to;
        if (latest != null) to.accept(latest);
    }
}

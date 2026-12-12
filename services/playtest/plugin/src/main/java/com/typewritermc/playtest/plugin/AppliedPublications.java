package com.typewritermc.playtest.plugin;

import java.util.function.Consumer;
import java.util.function.IntSupplier;

/**
 * What the Typewriter engine on this Paper runs, for the game pool: the engine reports each publication
 * it applies to {@link #PAPER} with {@link #applied}, and the pool hears it with the last tick that ended
 * before, so an attempt that wrote content knows when that content runs here and which tick its windows
 * count from. A report made before the pool connection exists is sent once it does. Any thread may report.
 */
public final class AppliedPublications {
    /** This Paper's reports, dated by the work ledger's ticks. */
    public static final AppliedPublications PAPER = new AppliedPublications(PlayerWork.LEDGER::lastEnded);

    /** The engine applied {@code publication} after tick {@code tick} ended: it runs from the next tick on. */
    public record Applied(String publication, int tick) {}

    private final IntSupplier lastEnded;
    private Consumer<Applied> pool;
    private Applied latest;

    /** Dates each report with the last tick that ended, as {@code lastEnded} gives it when the report is made. */
    AppliedPublications(IntSupplier lastEnded) {
        this.lastEnded = lastEnded;
    }

    /** The Typewriter engine on this Paper runs {@code publication} now. */
    public synchronized void applied(String publication) {
        latest = new Applied(publication, lastEnded.getAsInt());
        PlayerWork.LEDGER.note("applied publication " + publication, null);
        if (pool != null) pool.accept(latest);
    }

    /** Sends every later report to {@code to}, and the latest one at once when there is one. */
    synchronized void sendTo(Consumer<Applied> to) {
        pool = to;
        if (latest != null) to.accept(latest);
    }
}

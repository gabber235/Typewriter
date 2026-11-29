package com.typewritermc.playtest.plugin;

import java.util.ArrayList;
import java.util.List;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Whether this Paper is ready to serve attempts: every {@link ReadyHold} a plugin took is released, such
 * as Typewriter's first rollout reaching active, and no counted work is open, hung work included. Until
 * then the game pool lets no player join the Paper, so an attempt shares no tick with the Paper's own
 * start. A Paper not ready {@link #LIMIT_NANOS} after it connected to the game pool is reported with
 * what it still waited for, and serves no attempt.
 *
 * <p>Plugins take their holds while they enable, before the plugin asks for the first time. Any thread
 * takes and releases a hold; the main thread asks.
 */
final class Readiness {
    /** How long a Paper may take to become ready, counted from its connection to the game pool. */
    static final long LIMIT_NANOS = 60_000_000_000L;

    /** The readiness of this Paper, which plugins hold through {@link ReadyHold#take}. */
    static final Readiness PAPER = new Readiness(PlayerWork.LEDGER);

    /** What the pool hears: no [failure] when the Paper is ready, or what it still waited for. */
    record Verdict(String failure) {}

    private final WorkLedger work;
    private final Set<ReadyHold> holds = ConcurrentHashMap.newKeySet();

    Readiness(WorkLedger work) {
        this.work = work;
    }

    /** A plugin waits for [awaited] to be up before players may use this Paper, until it releases the hold. */
    ReadyHold hold(String awaited) {
        var hold = new ReadyHold(awaited, holds::remove);
        holds.add(hold);
        return hold;
    }

    /**
     * Null while the Paper, connected to the pool [waitedNanos] ago, is not ready and may still become so; otherwise
     * the verdict, once.
     */
    Verdict verdict(long waitedNanos) {
        List<String> awaited = new ArrayList<>();
        for (ReadyHold hold : holds) awaited.add(hold.awaited());
        List<String> open = work.open();
        if (awaited.isEmpty() && open.isEmpty()) return new Verdict(null);
        if (waitedNanos < LIMIT_NANOS) return null;
        List<String> waits = new ArrayList<>(awaited);
        if (!open.isEmpty()) waits.add("its open work: " + String.join(", ", open));
        return new Verdict("it still waited, " + LIMIT_NANOS / 1_000_000_000L + " s after it connected to the pool, for " + String.join(", and for ", waits));
    }
}

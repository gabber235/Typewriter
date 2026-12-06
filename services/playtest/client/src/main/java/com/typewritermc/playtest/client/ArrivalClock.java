package com.typewritermc.playtest.client;

/**
 * The server tick something arriving now belongs to: it arrived after the last tick the client knows ended, so it
 * shows from the next tick on. Paper tells a joining client the last tick that ended before it ran the join, before
 * anything the join sends, and each step ping names the tick that just ended, whether or not the client steps yet. A
 * client that left its Paper knows no tick until the next Paper's join tick: stamping then would date what arrives on
 * the Paper it left or on none, so it fails instead.
 */
final class ArrivalClock {
    private static final int UNKNOWN = Integer.MIN_VALUE;

    private int lastEnded = UNKNOWN;

    /** Paper ran this client's join after tick {@code lastEnded} ended. */
    void joined(int lastEnded) {
        this.lastEnded = lastEnded;
    }

    /** A step ping arrived: tick {@code tick} ended. */
    void pinged(int tick) {
        lastEnded = tick;
    }

    /** The client left its Paper, whose ticks no longer date anything. */
    void left() {
        lastEnded = UNKNOWN;
    }

    /** The tick something arriving now shows in. */
    int arrivalTick() {
        if (lastEnded == UNKNOWN) {
            throw new IllegalStateException("Something arrived before Paper sent this client its join tick, so no tick dates it");
        }
        return lastEnded + 1;
    }
}

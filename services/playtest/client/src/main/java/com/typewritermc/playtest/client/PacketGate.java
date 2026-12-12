package com.typewritermc.playtest.client;

import java.util.Queue;
import java.util.function.Consumer;

/**
 * Stops the client's packet handling at a step ping until the client ran that ping's tick. What Paper sends after
 * step ping N belongs to tick N + 1: handled in the same pass as the ping, before tick N ran, it would show in the
 * record of tick N, a tick early, whenever it arrived soon enough to share that pass. The game's own loop asks
 * {@link #holds()} before each packet; once tick N ran, handling goes on up to the next step ping. Render thread only.
 */
final class PacketGate {
    private boolean held;

    /** A step ping was handled while the client steps: nothing after it is handled before its tick ran. */
    void stepPinged() {
        held = true;
    }

    /** The client ran the tick of the step ping it stopped at. */
    void tickRan() {
        held = false;
    }

    /** The client left its Paper: no tick of that Paper will run, so nothing waits for one. */
    void left() {
        held = false;
    }

    /** Whether the packets still queued wait for the tick of the step ping handled last. */
    boolean holds() {
        return held;
    }

    /** Handles [queue] in order as the game's loop does, stopping where {@link #holds()} says. */
    <T> void drain(Queue<T> queue, Consumer<T> handle) {
        while (!holds() && !queue.isEmpty()) handle.accept(queue.poll());
    }
}

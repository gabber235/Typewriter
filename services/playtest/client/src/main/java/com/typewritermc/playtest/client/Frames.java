package com.typewritermc.playtest.client;

import java.util.concurrent.TimeUnit;
import java.util.concurrent.locks.LockSupport;
import net.minecraft.client.Minecraft;

/**
 * Which frames draw. The client draws as any client does, and the end of every drawn frame hands what it
 * showed to the {@link Perceiver}. A client that lost its Paper draws nothing until the pool names one
 * again, and idles between loop passes meanwhile. Render thread only.
 */
final class Frames {
    private static final long WAITING_PARK_NANOS = TimeUnit.MILLISECONDS.toNanos(50);

    private static boolean draws = true;

    private Frames() {}

    /** Head of {@code Minecraft.runTick}: without a Paper the client only waits for the pool. */
    static void beforeRunTick() {
        if (Session.waiting()) LockSupport.parkNanos(WAITING_PARK_NANOS);
    }

    /** Start of {@code Minecraft.renderFrame}, where it acquires the window's next texture: whether the frame draws. */
    static boolean begin(Minecraft mc) {
        draws = !Session.waiting();
        if (draws) Perceiver.beginFrame(mc);
        return draws;
    }

    static boolean draws() {
        return draws;
    }

    /** After the frame's draw: the record of what it showed goes out when it changed. */
    static void end(Minecraft mc) {
        if (draws) Perceiver.endFrame(mc);
    }
}

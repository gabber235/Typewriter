package com.typewritermc.playtest.plugin;

import java.util.ArrayList;
import java.util.Collection;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.function.BiConsumer;
import java.util.function.BooleanSupplier;
import java.util.function.Consumer;
import java.util.function.IntConsumer;
import java.util.function.LongSupplier;
import java.util.function.Predicate;

/**
 * Decides when the stepped Paper runs its next tick. Main thread only, between ticks.
 *
 * <p>While a player waits in a window, its client runs an input that needs ticks, or a probe's effect is
 * on its way to it, the next tick runs once every client acked the tick that ended last, claimed or
 * free, so server and clients move one tick at a time and no client lags behind: a free client that fell
 * behind would hold back every attempt once claimed. Once a window's last tick ended and was acked, the
 * player gets the window's barrier. With none of these, Paper still ticks once a second, or its watchdog stops it and
 * keepalives stop.
 *
 * <p>A probe's effect reached its player once a tick after the probe ended with nothing left to send to
 * that player, the main thread ran every task queued before that, and the client acked a tick whose
 * step ping went out after them: a client handles packets in order, so it then holds all of them.
 *
 * <p>No tick runs, not even the idle one, while the {@link WorkLedger} says a claimed player's counted
 * work holds it, so work takes no ticks from any attempt's windows; work that hangs is reported at its
 * deadline by the ledger and holds no tick from then on. An attempt is settled once its players' work is quiet, stepping on
 * meanwhile so work handed to Bukkit's async scheduler can start; work still not quiet after {@link #SETTLE_TICKS} ticks
 * of the settle, as a trigger cycle with no wait, is hung, and the settle completes.
 *
 * <p>At a pace, such a tick is granted no sooner than the pace after the tick before it, as a server
 * that runs slower would run it; the ticks a window holds at must not change with the pace.
 *
 * <p>Between two ticks of a window, while the requirement reads its state checks, no tick runs on this
 * Paper either, idle or for another window, so a slow read costs wall time and never a tick of the
 * window; the window holds its Paper from its first tick until the requirement stops it.
 *
 * <p>A client that {@link Acks} finds stalled holds back no tick from then on, and counts as lost. Nor
 * does a client whose connection closed: Paper notices its player leave only in the next tick. A lost
 * player's counted work still holds back ticks until its attempt releases it.
 */
final class StepPolicy {
    /** Step pings carry the tick plus this, so they never collide with a barrier. */
    static final int STEP_BASE = 1 << 30;

    /** A join tick ping carries the last tick that ended before the join, plus one, plus this; smaller ids are barriers. */
    static final int JOIN_BASE = 1 << 29;

    /** How many ticks an attempt's settle runs before its players' open work is hung. */
    static final int SETTLE_TICKS = 20;

    private static final long IDLE_TICK_NANOS = 1_000_000_000L;
    private static final int UNCONFIRMED = Integer.MAX_VALUE;

    private record Window(int until, int barrier) {}

    /** Work that ran after tick [ranAfter], waiting until its effect reached the clients of [waiting]. */
    private static final class Delivery {
        final Set<UUID> waiting;
        final int ranAfter;
        final IntConsumer done;
        final Map<UUID, Integer> confirmedBy = new HashMap<>();

        Delivery(Collection<UUID> players, int ranAfter, IntConsumer done) {
            this.waiting = new HashSet<>(players);
            this.ranAfter = ranAfter;
            this.done = done;
        }
    }

    /** An attempt whose body ended after tick [from], waiting until its [players]' counted work is quiet. */
    private record Settling(Set<UUID> players, int from, Runnable done) {}

    private final BooleanSupplier tickPending;
    private final Runnable grantTick;
    private final Set<UUID> claimed = new HashSet<>();
    // The last tick that ended before each player's latest join, until a resume counts from it.
    private final Map<UUID, Integer> joinedAfter = new HashMap<>();
    // Each claimed player's rejoin, a stimulus counted from its join until its resume, once its client is in the world.
    private final Map<UUID, WorkLedger.Entry> rejoining = new HashMap<>();
    /** Players whose window runs, from its first tick until the requirement stops it. */
    private final Set<UUID> stepping = new HashSet<>();
    private final List<Settling> settling = new ArrayList<>();
    private final Map<UUID, Window> windows = new HashMap<>();
    private final Set<UUID> busy = new HashSet<>();
    private final List<Delivery> deliveries = new ArrayList<>();
    private final BiConsumer<UUID, Integer> sendBarrier;
    private final Predicate<UUID> nothingLeftToSend;
    private final Consumer<Runnable> queueOnMain;
    private final WorkLedger work;
    private final Consumer<WorkLedger.Hung> reportEnded;
    private final Acks acks;
    private final Consumer<Acks.Stalled> reportStalled;
    private final Predicate<UUID> connected;
    private final LongSupplier nanoTime;
    private int lastEnded = -1;
    private long lastIdleTick;
    private long paceNanos;
    private boolean grantedStepped;
    private long lastGranted;

    /**
     * @param tickPending whether a granted tick has not started yet
     * @param grantTick grants Paper one more tick
     * @param nothingLeftToSend whether Paper has nothing more to send the player, now or from work in
     *     flight off the main thread
     * @param queueOnMain queues a task behind every task the main thread holds, even from the main thread
     * @param work the work plugins count for each player
     * @param reportEnded tells the pool that work reported hung ended
     * @param acks the tick each client acked last
     * @param reportStalled tells the pool that a client stalled
     * @param connected whether the player's client is still connected to Paper
     * @param nanoTime the wall clock, in nanoseconds
     */
    StepPolicy(
            BooleanSupplier tickPending,
            Runnable grantTick,
            BiConsumer<UUID, Integer> sendBarrier,
            Predicate<UUID> nothingLeftToSend,
            Consumer<Runnable> queueOnMain,
            WorkLedger work,
            Consumer<WorkLedger.Hung> reportEnded,
            Acks acks,
            Consumer<Acks.Stalled> reportStalled,
            Predicate<UUID> connected,
            LongSupplier nanoTime) {
        this.tickPending = tickPending;
        this.grantTick = grantTick;
        this.sendBarrier = sendBarrier;
        this.nothingLeftToSend = nothingLeftToSend;
        this.queueOnMain = queueOnMain;
        this.work = work;
        this.reportEnded = reportEnded;
        this.acks = acks;
        this.reportStalled = reportStalled;
        this.connected = connected;
        this.nanoTime = nanoTime;
    }

    /** The tick that ended last; a stimulus between ticks takes effect from the next one. */
    int lastEnded() {
        return lastEnded;
    }

    void tickEnded(int tick) {
        lastEnded = tick;
        acks.tickEnded(tick);
        for (Delivery delivery : deliveries) {
            if (tick <= delivery.ranAfter) continue;
            for (UUID player : delivery.waiting) {
                if (delivery.confirmedBy.containsKey(player) || !nothingLeftToSend.test(player)) continue;
                delivery.confirmedBy.put(player, UNCONFIRMED);
                // The next step ping goes out after every packet the tasks queued so far send.
                queueOnMain.accept(() -> delivery.confirmedBy.put(player, lastEnded + 1));
            }
        }
    }

    /** The player's client ran and perceived [tick]; [busy] while an input waits to start or needs further ticks. */
    void acked(UUID player, int tick, boolean busy) {
        acks.acked(player, tick);
        work.note("ack " + tick + (busy ? " busy" : ""), Set.of(player));
        if (busy) this.busy.add(player);
        else this.busy.remove(player);
    }

    /** [players] belong to an attempt: from now on the work their plugins count holds back ticks. */
    void claim(Collection<UUID> players) {
        claimed.addAll(players);
        work.claimed(claimed);
        work.note("claim", Set.copyOf(players));
    }

    /** [players]' attempt ended: their work holds back no tick and their windows close without a barrier. */
    void release(Collection<UUID> players) {
        claimed.removeAll(players);
        work.claimed(claimed);
        for (UUID player : players) {
            WorkLedger.Entry rejoin = rejoining.remove(player);
            if (rejoin != null) rejoin.end();
        }
        work.note("release", Set.copyOf(players));
        players.forEach(windows::remove);
        players.forEach(stepping::remove);
    }

    /**
     * [player] left Paper: nothing waits for its client any more, but it stays claimed until its attempt
     * releases it, so work counted for it while it is away, a rejoin's included, still holds back ticks.
     */
    void lose(UUID player) {
        WorkLedger.Entry rejoin = rejoining.remove(player);
        if (rejoin != null) rejoin.end();
        windows.remove(player);
        stepping.remove(player);
        busy.remove(player);
        acks.lose(player);
        for (Delivery delivery : deliveries) delivery.waiting.remove(player);
    }

    /**
     * From now on a tick a window, input, delivery or settle waits for is granted no sooner than [millis]
     * of wall clock after the tick before it was granted; 0 grants it as soon as nothing holds it back. The
     * pool paces a Paper only while no attempt runs on it, so a pace never changes inside an attempt.
     */
    void pace(int millis) {
        paceNanos = millis * 1_000_000L;
    }

    void stepUntil(UUID player, int tick, int barrier) {
        windows.put(player, new Window(tick, barrier));
        stepping.add(player);
        work.note("window until " + tick, Set.of(player));
    }

    void stop(UUID player) {
        windows.remove(player);
        stepping.remove(player);
    }

    /**
     * Work for [players] just ran; [done] runs once its effect reached each of their clients, with the
     * tick after which every one of them holds it. How many ticks that takes follows the wall clock, so
     * whatever counts ticks from the moment they hold it counts from that tick.
     */
    void deliver(Collection<UUID> players, IntConsumer done) {
        Set<UUID> to = Set.copyOf(players);
        work.note("delivery opened", to);
        deliveries.add(new Delivery(players, lastEnded, ranAfter -> {
            work.note("delivery done after " + ranAfter, to);
            done.accept(ranAfter);
        }));
    }

    /**
     * [player]'s join is about to run on this Paper, before Paper sends it anything: what its join runs shows from the
     * next tick on. A claimed player's join, a rejoin, holds every tick until its resume. Returns the ping that tells
     * its client so, which dates what arrives until its first step ping.
     */
    int joined(UUID player) {
        joinedAfter.put(player, lastEnded);
        // A claimed player's rejoin is a stimulus: no tick runs, idle or for another attempt, until its client is in the
        // world and its resume grants the ticks its own delivery needs.
        if (claimed.contains(player)) {
            WorkLedger.Entry previous = rejoining.put(player, work.stimulus(Set.of(player), "rejoin"));
            if (previous != null) previous.end();
        }
        return JOIN_BASE + lastEnded + 1;
    }

    /**
     * [players] joined again, after a quit or a restart, and their clients are in the world: a rejoin's hold ends, and
     * the delivery grants the ticks it needs, the step ping that starts each client stepping and its chunks. [done]
     * runs once each of their clients holds all Paper sent it, with the last tick that ended before the first of them joined, as a probe counts from the tick before it ran,
     * so what their joins ran counts however many ticks the delivery took.
     */
    void resume(Collection<UUID> players, IntConsumer done) {
        int from = lastEnded;
        for (UUID player : players) {
            WorkLedger.Entry rejoin = rejoining.remove(player);
            if (rejoin != null) rejoin.end();
            Integer joined = joinedAfter.remove(player);
            if (joined != null) from = Math.min(from, joined);
        }
        int ranAfter = from;
        deliver(players, back -> done.accept(ranAfter));
    }

    /**
     * [players]' attempt ended its body; [done] runs once their counted work is quiet, or once {@link #SETTLE_TICKS}
     * ticks ran and it still is not, after the ledger reported each open work of theirs hung.
     */
    void settle(Collection<UUID> players, Runnable done) {
        settling.add(new Settling(Set.copyOf(players), lastEnded, done));
    }

    /**
     * One idle pass between ticks: reports ended hung work and stalled clients, finishes
     * deliveries and settled attempts, grants the next tick or sends barriers.
     */
    void run() {
        if (tickPending.getAsBoolean()) return;
        work.ended().forEach(reportEnded);
        // A client whose connection closed acks nothing more, and Paper notices its player leave only in a tick.
        for (UUID player : acks.watched()) {
            if (!connected.test(player)) lose(player);
        }
        for (Acks.Stalled stalled : acks.stalled()) {
            lose(stalled.player());
            reportStalled.accept(stalled);
        }
        for (Iterator<Delivery> open = deliveries.iterator(); open.hasNext(); ) {
            Delivery delivery = open.next();
            delivery.waiting.removeIf(player -> acks.lastAcked(player) >= delivery.confirmedBy.getOrDefault(player, UNCONFIRMED));
            if (!delivery.waiting.isEmpty()) continue;
            open.remove();
            delivery.done.accept(lastEnded);
        }
        for (Iterator<Settling> open = settling.iterator(); open.hasNext(); ) {
            Settling settled = open.next();
            if (!work.quiet(settled.players())) {
                if (lastEnded - settled.from() < SETTLE_TICKS) continue;
                work.hangUnquiet(settled.players());
            }
            open.remove();
            settled.done().run();
        }
        if (work.holds(claimed, lastEnded + 1)) return;
        if (windows.isEmpty() && busy.isEmpty() && deliveries.isEmpty() && settling.isEmpty()) {
            if (readingBetweenTicks()) return;
            long now = nanoTime.getAsLong();
            if (now - lastIdleTick >= IDLE_TICK_NANOS) {
                lastIdleTick = now;
                grantTick.run();
            }
            return;
        }
        if (!acks.allCaughtUp()) return;
        for (Iterator<Map.Entry<UUID, Window>> open = windows.entrySet().iterator(); open.hasNext(); ) {
            var window = open.next();
            if (lastEnded >= window.getValue().until()) {
                sendBarrier.accept(window.getKey(), window.getValue().barrier());
                open.remove();
            }
        }
        if (readingBetweenTicks()) return;
        if (windows.isEmpty() && busy.isEmpty() && deliveries.isEmpty() && settling.isEmpty()) return;
        long now = nanoTime.getAsLong();
        if (grantedStepped && now - lastGranted < paceNanos) return;
        grantedStepped = true;
        lastGranted = now;
        grantTick.run();
    }

    /** Whether a window between two of its ticks reads its state checks: no tick may run, though its due barriers still go out. */
    private boolean readingBetweenTicks() {
        return !windows.keySet().containsAll(stepping);
    }
}

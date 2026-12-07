package com.typewritermc.playtest.plugin;

import java.util.ArrayList;
import java.util.Collection;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.function.Consumer;

/**
 * The work plugins count for each player through {@link PlayerWork}, and when it holds the stepped
 * Paper's next tick. Any thread begins and ends work; the main thread tells the ledger where the ticks
 * are and asks it between ticks.
 *
 * <p>Work that already runs when it begins holds the next tick to start until it ends. A task handed to
 * Bukkit's async scheduler starts only at the next tick's heartbeat, so it lets that tick start and
 * holds every tick after it until it ends. Work that still runs
 * {@link #HUNG_NANOS} after it began is hung: reported once, it holds no tick from then on, and it is
 * never cancelled; once it ends, that is reported once too, so its player can come back to the pool.
 *
 * <p>Each piece of work has a deadline, {@link #HUNG_NANOS} after it began, or {@link #STIMULUS_HUNG_NANOS}
 * for a {@link #stimulus}. One watchdog, on a thread of its own, wakes at the earliest deadline of open work:
 * the main thread may spend that moment in one long tick, and the report must reach the pool while the work
 * still runs, before anything the work does later. The watchdog reports every piece due, then sleeps until
 * the next deadline. The deadline alone decides hung, and the end of hung work is reported only after its
 * hang.
 *
 * <p>Parked work waits for something a tick steps, such as a chain waiting for its tick's end: it holds
 * no tick and never hangs, yet keeps its players from being quiet until it ends.
 *
 * <p>When an attempt's settle runs out of ticks while its players' work is still open, as a trigger cycle
 * with no wait whose hops park the next one forever, {@link #hangUnquiet} reports each open work hung by
 * name; that hang ends once the players are quiet.
 *
 * <p>Every begin, park, end, failure and hang, every tick's start and end, and each {@link #note} goes to the
 * {@link #recordTo records} as it happens, with the tick running then and the last tick that ended, so a run can
 * show which work spanned which ticks and which work no tick waited for.
 */
final class WorkLedger {
    /** How long work may run before it is reported as hung. */
    static final long HUNG_NANOS = 1_000_000_000L;

    /**
     * How long a stimulus may take before it is reported as hung: a rejoin's client loads a world and a content apply
     * fetches and installs a publication, both far slower than work a tick waits for, yet each must end.
     */
    static final long STIMULUS_HUNG_NANOS = 10_000_000_000L;

    /**
     * The work [name] of [players], which began after tick [beganAfter], still ran {@link #HUNG_NANOS}
     * later. Work for no player is the work of the players claimed at its deadline.
     */
    record Hung(Set<UUID> players, String name, int beganAfter, Limit limit) {}

    /** What hung work outlasted. */
    enum Limit {
        /** It still ran {@link #HUNG_NANOS} after it began. */
        RUNNING,
        /** Its players' work was still not quiet when their attempt's settle ran out of ticks. */
        SETTLE,
        /** A stimulus still ran {@link #STIMULUS_HUNG_NANOS} after it began. */
        STIMULUS
    }

    /** Players whose settle ran out while their work was open, and the hangs they were told about. */
    private record Unquiet(Set<UUID> players, List<Hung> reported) {}

    /**
     * The work [name] of [players], which began after tick [beganAfter], ended without its effect because
     * of [cause]. Work for no player is the work of the players claimed when it failed.
     */
    record Failed(Set<UUID> players, String name, int beganAfter, String cause) {}

    /**
     * What happened to work [id] [name] of [players] (null: of every claimed player), or to a tick or a {@link #note},
     * whose id is 0: in tick [running], or between ticks while it is -1, after tick [lastEnded], at [nanos] of the
     * watch's clock.
     */
    record Record(Kind kind, long id, String name, Set<UUID> players, int running, int lastEnded, long nanos) {
        /** What a record tells. */
        enum Kind {
            TICK_START,
            TICK_END,
            /** Work that already runs began. */
            BEGIN,
            /** Work handed to Bukkit's async scheduler began. */
            SCHEDULE,
            /** Parked work began. */
            PARK,
            /** A stimulus began. */
            STIMULUS,
            END,
            FAIL,
            /** Work outlasted its limit and holds no tick from then on. */
            HANG,
            /** A moment no work spans, such as a publication the engine applied. */
            NOTE
        }
    }

    /** One piece of counted work, from its begin until {@link #end()}. */
    final class Entry {
        private final long id = nextId.incrementAndGet();
        private final Set<UUID> players;
        private final String name;
        private final int beganAfter;
        private final int holdsFrom;
        private final long dueNanos;
        private final Limit limit;
        // Whom the hang was reported to, which its end is reported to as well.
        private Set<UUID> reportedTo;
        // Set once the hang report went out; work that ends before then is reported ended by the deadline.
        private boolean reported;
        private boolean endedUnreported;

        private Entry(Set<UUID> players, String name, int beganAfter, int holdsFrom, long dueNanos, Limit limit) {
            this.players = players;
            this.name = name;
            this.beganAfter = beganAfter;
            this.holdsFrom = holdsFrom;
            this.dueNanos = dueNanos;
            this.limit = limit;
        }

        /**
         * The work is done; ending it again does nothing. Hung work is reported ended only once its hang
         * report went out, so the pool never hears the end before the hang.
         */
        void end() {
            synchronized (WorkLedger.this) {
                boolean open = counted.remove(this) || parked.remove(this);
                if (!open && !hung.contains(this)) return;
                record(Record.Kind.END, this);
                if (!open) endHung();
            }
        }

        /**
         * The work ended without its effect because of [cause]: reported once, now, on this thread, and it
         * holds no tick from then on. Hung work that fails ends as hung work does; ending it again does
         * nothing.
         */
        void failed(String cause) {
            Failed report;
            synchronized (WorkLedger.this) {
                if (!counted.remove(this) && !parked.remove(this)) {
                    if (hung.contains(this)) record(Record.Kind.END, this);
                    endHung();
                    return;
                }
                record(Record.Kind.FAIL, this);
                report = new Failed(players == null ? claimed : players, name, beganAfter, cause);
            }
            reportFailed.accept(report);
        }

        private void endHung() {
            if (!hung.remove(this)) return;
            if (reported) ended.add(this);
            else endedUnreported = true;
        }

        /** Whether this is work of any of [claimed]; work for no player is everyone's. */
        private boolean of(Collection<UUID> claimed) {
            if (players == null) return !claimed.isEmpty();
            for (UUID player : players) {
                if (claimed.contains(player)) return true;
            }
            return false;
        }

        private Hung report() {
            return new Hung(reportedTo, name, beganAfter, limit);
        }
    }

    /** The watchdog's clock and its alarm, which tests replace with time of their own. */
    interface Watch {
        /** Now, in nanoseconds of a monotonic clock. */
        long nanoTime();

        /** Runs [task] once, [nanos] from now, off the main thread. */
        void after(long nanos, Runnable task);
    }

    /** The monotonic clock, and one daemon thread that runs the watchdog. */
    static Watch watchThread() {
        ScheduledExecutorService thread = Executors.newSingleThreadScheduledExecutor(task -> {
            var named = new Thread(task, "playtest-work-watchdog");
            named.setDaemon(true);
            return named;
        });
        return new Watch() {
            @Override
            public long nanoTime() {
                return System.nanoTime();
            }

            @Override
            public void after(long nanos, Runnable task) {
                thread.schedule(task, nanos, TimeUnit.NANOSECONDS);
            }
        };
    }

    private final Watch watch;
    private volatile Consumer<Hung> reportHung = hung -> {};
    private volatile Consumer<Failed> reportFailed = failed -> {};
    private volatile Set<UUID> claimed = Set.of();
    private volatile Consumer<Record> records = record -> {};
    private final AtomicLong nextId = new AtomicLong();
    // Work that is neither ended nor hung, in begin order.
    private final Set<Entry> counted = new LinkedHashSet<>();
    // Parked work, which holds no tick and never hangs, yet keeps its players from being quiet.
    private final Set<Entry> parked = new LinkedHashSet<>();
    // Whether the watchdog is set to wake for the oldest open work.
    private boolean watching;
    // When the watchdog's next alarm is due.
    private long alarmNanos;
    // Hung work that still runs, and hung work that ended since the last report.
    private final List<Entry> hung = new ArrayList<>();
    private final List<Entry> ended = new ArrayList<>();
    // Players whose settle ran out, until their work is quiet.
    private final List<Unquiet> unquiet = new ArrayList<>();
    // The holds of the facts attempts expect, by fact, until a plugin reports it.
    private final Map<String, List<Entry>> expected = new HashMap<>();
    private int lastEnded = -1;
    private int running = -1;

    WorkLedger(Watch watch) {
        this.watch = watch;
    }

    /** Hung work goes to [report], from the watchdog's thread or the thread that ended the work. */
    void reportHungTo(Consumer<Hung> report) {
        reportHung = report;
    }

    /** Every record goes to [to], on the thread that made it, in the order the ledger saw them. */
    void recordTo(Consumer<Record> to) {
        records = to;
    }

    /** [players] are claimed now: work for no player is theirs when it hangs or fails. Main thread. */
    void claimed(Set<UUID> players) {
        claimed = Set.copyOf(players);
    }

    /** Failed work goes to [report], from the thread that failed it. */
    void reportFailedTo(Consumer<Failed> report) {
        reportFailed = report;
    }

    /** Paper started [tick]. Main thread. */
    synchronized void tickStarted(int tick) {
        running = tick;
        record(Record.Kind.TICK_START, 0, "", null);
    }

    /** Paper ended [tick]. Main thread. */
    synchronized void tickEnded(int tick) {
        lastEnded = tick;
        running = -1;
        record(Record.Kind.TICK_END, 0, "", null);
    }

    /** Something happened that no work spans, such as a publication the engine applied, for [players] (null: for everyone). Any thread. */
    synchronized void note(String name, Set<UUID> players) {
        record(Record.Kind.NOTE, 0, name, players == null ? null : Set.copyOf(players));
    }

    /**
     * A plugin began work [name] for [players] (null: for every claimed player) that already runs; it
     * holds the next tick to start. Any thread.
     */
    synchronized Entry begin(Set<UUID> players, String name) {
        return record(Record.Kind.BEGIN, count(players, name, nextToStart()));
    }

    /** The last tick that ended, or -1 before the first. */
    synchronized int lastEnded() {
        return lastEnded;
    }

    /**
     * A stimulus [name] for [players] (null: for every claimed player) begins now: something the game delivers to
     * them, such as a rejoin until its client steps again or a content apply, from its delivery pass's start or its
     * change notice's arrival, until the engine runs it. It holds the next tick to start as running work does, but
     * hangs only at {@link #STIMULUS_HUNG_NANOS}. Any thread.
     */
    synchronized Entry stimulus(Set<UUID> players, String name) {
        return record(Record.Kind.STIMULUS, count(players, name, nextToStart(), STIMULUS_HUNG_NANOS, Limit.STIMULUS));
    }

    /**
     * The attempt of [players] is about to cause a change outside Paper whose effect reaches Paper as [fact]: their
     * ticks wait from now until {@link #factHappened} reports it. The fact stands in for a change from outside Paper,
     * so it is a stimulus: one not reported within {@link #STIMULUS_HUNG_NANOS} is hung work named "expected fact"
     * and the fact. Any thread.
     */
    synchronized void expect(Set<UUID> players, String fact) {
        expected.computeIfAbsent(fact, key -> new ArrayList<>()).add(stimulus(players, "expected fact " + fact));
    }

    /**
     * A change from outside Paper took effect here as [fact]: every attempt that expects it stops waiting for it. A
     * fact no attempt expects changes nothing. Any thread.
     */
    synchronized void factHappened(String fact) {
        List<Entry> waiting = expected.remove(fact);
        if (waiting != null) waiting.forEach(Entry::end);
    }

    /**
     * [player]'s plugin handed work [name] to Bukkit's async scheduler; it lets the next tick start, whose
     * heartbeat starts it, and holds the one after. Any thread.
     */
    synchronized Entry schedule(Set<UUID> players, String name) {
        return record(Record.Kind.SCHEDULE, count(players, name, nextToStart() + 1));
    }

    /**
     * A plugin parked work [name] for [players] (null: for every claimed player) until something the tick
     * steps picks it up, such as a chain waiting for its tick's end: it holds no tick, since a tick is what
     * it waits for, and never hangs, yet its players are not quiet until it ends. Whatever picks it up
     * begins its running work before the parked work ends. Any thread.
     */
    synchronized Entry park(Set<UUID> players, String name) {
        var entry = new Entry(players == null ? null : Set.copyOf(players), name, lastEnded, Integer.MAX_VALUE, Long.MAX_VALUE, Limit.RUNNING);
        parked.add(entry);
        return record(Record.Kind.PARK, entry);
    }

    private Entry record(Record.Kind kind, Entry entry) {
        record(kind, entry.id, entry.name, entry.players);
        return entry;
    }

    private void record(Record.Kind kind, long id, String name, Set<UUID> players) {
        records.accept(new Record(kind, id, name, players, running, lastEnded, watch.nanoTime()));
    }

    private int nextToStart() {
        return (running >= 0 ? running : lastEnded) + 1;
    }

    private Entry count(Set<UUID> players, String name, int holdsFrom) {
        return count(players, name, holdsFrom, HUNG_NANOS, Limit.RUNNING);
    }

    private Entry count(Set<UUID> players, String name, int holdsFrom, long limitNanos, Limit limit) {
        var entry = new Entry(
                players == null ? null : Set.copyOf(players), name, lastEnded, holdsFrom, watch.nanoTime() + limitNanos, limit);
        counted.add(entry);
        if (!watching || entry.dueNanos < alarmNanos) watchFor(entry.dueNanos);
        return entry;
    }

    // An alarm set for a later deadline still wakes; waking early or twice only finds nothing due.
    private void watchFor(long dueNanos) {
        watching = true;
        alarmNanos = dueNanos;
        watch.after(Math.max(0, dueNanos - watch.nanoTime()), this::wake);
    }

    /** Whether work of any of [players] holds [tick] from starting. */
    synchronized boolean holds(Collection<UUID> players, int tick) {
        for (Entry entry : counted) {
            if (tick >= entry.holdsFrom && entry.of(players)) return true;
        }
        return false;
    }

    /** Whether none of [players] has work that is neither ended nor hung, parked work included. */
    synchronized boolean quiet(Collection<UUID> players) {
        for (Entry entry : counted) {
            if (entry.of(players)) return false;
        }
        for (Entry entry : parked) {
            if (entry.of(players)) return false;
        }
        return true;
    }

    /** The name of every work that still runs, hung and parked work included, oldest first. */
    synchronized List<String> open() {
        List<String> names = new ArrayList<>();
        for (Entry entry : hung) names.add(entry.name);
        for (Entry entry : counted) names.add(entry.name);
        for (Entry entry : parked) names.add(entry.name);
        return names;
    }

    /**
     * [players]' attempt ran out of settle ticks while their work was open, as a trigger cycle with no wait never
     * ends: each open work of theirs is reported hung by name, oldest first, now, on this thread. Their work is
     * never cancelled; its end is reported once they are quiet, since a cycle's parked hops end and begin again
     * all the time. Main thread.
     */
    void hangUnquiet(Collection<UUID> players) {
        Set<UUID> of = Set.copyOf(players);
        List<Hung> reports = new ArrayList<>();
        synchronized (this) {
            Set<String> named = new LinkedHashSet<>();
            for (Set<Entry> open : List.of(counted, parked)) {
                for (Entry entry : open) {
                    if (entry.of(of) && named.add(entry.name)) {
                        reports.add(new Hung(of, entry.name, entry.beganAfter, Limit.SETTLE));
                    }
                }
            }
            reports.sort(Comparator.comparingInt(Hung::beganAfter));
            unquiet.add(new Unquiet(of, List.copyOf(reports)));
        }
        reports.forEach(reportHung);
    }

    /**
     * The hung work that ended since the last call, each reported once: work hung while it ran once it ended, and
     * work hung by a settle once its players are quiet.
     */
    synchronized List<Hung> ended() {
        List<Hung> reports = new ArrayList<>(ended.stream().map(Entry::report).toList());
        ended.clear();
        for (var open = unquiet.iterator(); open.hasNext(); ) {
            Unquiet stuck = open.next();
            if (!quiet(stuck.players())) continue;
            open.remove();
            reports.addAll(stuck.reported());
        }
        return reports;
    }

    /**
     * The watchdog woke: every open work whose deadline passed is hung and reported now, oldest first,
     * while it runs; work that ends while its report goes out is reported ended after it. Then the
     * watchdog sleeps until the deadline of the oldest work still open. Watchdog thread.
     */
    private void wake() {
        List<Entry> due = new ArrayList<>();
        synchronized (this) {
            watching = false;
            long now = watch.nanoTime();
            long next = Long.MAX_VALUE;
            for (var open = counted.iterator(); open.hasNext(); ) {
                Entry entry = open.next();
                if (entry.dueNanos > now) {
                    next = Math.min(next, entry.dueNanos);
                    continue;
                }
                open.remove();
                hung.add(entry);
                entry.reportedTo = entry.players == null ? claimed : entry.players;
                record(Record.Kind.HANG, entry);
                due.add(entry);
            }
            if (next != Long.MAX_VALUE) watchFor(next);
        }
        for (Entry entry : due) {
            reportHung.accept(entry.report());
            synchronized (this) {
                entry.reported = true;
                if (entry.endedUnreported) ended.add(entry);
            }
        }
    }
}

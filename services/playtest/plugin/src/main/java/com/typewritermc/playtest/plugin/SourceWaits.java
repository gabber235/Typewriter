package com.typewritermc.playtest.plugin;

import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;
import java.util.stream.Collectors;

/**
 * Waits until no source of an event is open on this Paper's engine. The engine reports each change of its open sources
 * with the limit within which a source closes once its last key left; a wait answers once no open source produces its
 * event, and fails at that limit with a report naming each source still open and the keys it serves. It holds no tick.
 * Each wait is answered exactly once, off the main thread.
 */
public final class SourceWaits {
    /** The waits of this Paper, which its engine's bridge reports to. */
    public static final SourceWaits PAPER = new SourceWaits(WorkLedger.watchThread());

    /** A source open on the engine: its class, the class of the event it produces, and each key it serves. */
    public record Open(String source, String event, List<String> keys) {}

    private record Wait(String event, long deadline, Consumer<String> done) {}

    private final WorkLedger.Watch watch;
    private final List<Wait> waits = new ArrayList<>();
    private List<Open> open = List.of();
    private long closeWithinNanos;

    SourceWaits(WorkLedger.Watch watch) {
        this.watch = watch;
    }

    /** The engine's open sources changed to [open]; a source closes within [closeWithinNanos] of its last key leaving. */
    public void sources(List<Open> open, long closeWithinNanos) {
        List<Runnable> answers = new ArrayList<>();
        synchronized (this) {
            this.open = List.copyOf(open);
            this.closeWithinNanos = closeWithinNanos;
            waits.removeIf(wait -> {
                if (openOf(wait.event()).isEmpty()) {
                    answers.add(() -> wait.done().accept(null));
                    return true;
                }
                return false;
            });
        }
        answers.forEach(Runnable::run);
    }

    /**
     * Calls [done] with null once no source of [event] is open, or with a report of the sources still open once the
     * engine's close limit passed since this call.
     */
    void await(String event, Consumer<String> done) {
        long limit;
        synchronized (this) {
            if (!openOf(event).isEmpty()) {
                limit = closeWithinNanos;
                waits.add(new Wait(event, watch.nanoTime() + limit, done));
            } else {
                limit = -1;
            }
        }
        if (limit < 0) {
            done.accept(null);
        } else {
            watch.after(limit, this::expire);
        }
    }

    private void expire() {
        List<Runnable> answers = new ArrayList<>();
        synchronized (this) {
            long now = watch.nanoTime();
            waits.removeIf(wait -> {
                if (wait.deadline() - now > 0) return false;
                String report = report(wait.event());
                answers.add(() -> wait.done().accept(report));
                return true;
            });
        }
        answers.forEach(Runnable::run);
    }

    private List<Open> openOf(String event) {
        return open.stream().filter(source -> source.event().equals(event)).toList();
    }

    private String report(String event) {
        String sources = openOf(event).stream()
                .map(source -> source.source() + " serving " + String.join(", ", source.keys()))
                .collect(Collectors.joining("; "));
        return "a source of " + event + " was still open " + closeWithinNanos / 1_000_000_000L
                + " s after the wait began, the limit within which the engine closes one: " + sources;
    }
}

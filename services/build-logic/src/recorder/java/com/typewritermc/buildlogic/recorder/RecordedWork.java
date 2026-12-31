package com.typewritermc.buildlogic.recorder;

import java.io.IOException;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;
import java.util.function.Supplier;

/**
 * The lines that suites ran in one process. Work whose result several suites share, such as loading a catalog, runs only
 * for the first of them, yet a change of it can break them all: so it counts for every suite that uses the result.
 */
public final class RecordedWork {
    /** What one suite, or one piece of shared work, ran itself, and the shared work it used. */
    public static final class Work {
        private final List<byte[]> ran = new ArrayList<>();
        private final Set<Work> used = new LinkedHashSet<>();
    }

    private final Supplier<byte[]> taken;
    private final Set<Work> open = new LinkedHashSet<>();

    /** What ran before the first suite: finding the tests runs the body of every suite, with the values it declares. */
    private final Work finding = new Work();

    /** Reads from [taken], which gives what ran since it was last asked, as JaCoCo writes it. */
    public RecordedWork(Supplier<byte[]> taken) {
        this.taken = taken;
        open.add(finding);
    }

    /** Starts the work of a suite, which needs what ran while the tests were found. */
    public synchronized Work beginSuite() {
        if (open.contains(finding)) end(finding);
        if (!open.isEmpty()) throw new IllegalStateException("A suite started before another ended, so their lines would mix");
        Work suite = begin();
        use(finding);
        return suite;
    }

    /** Starts work, which also counts for the work that is open around it. */
    public synchronized Work begin() {
        share();
        Work work = new Work();
        open.add(work);
        return work;
    }

    public synchronized void end(Work work) {
        share();
        open.remove(work);
    }

    /** Says that all open work uses the result of [work]. */
    public synchronized void use(Work work) {
        for (Work user : open) if (user != work) user.used.add(work);
    }

    /** Writes what [work] ran and used, one JaCoCo recording after the other, which its reader joins. */
    public synchronized void write(Work work, OutputStream into) throws IOException {
        Set<Work> all = new LinkedHashSet<>();
        collect(work, all);
        for (Work each : all) for (byte[] ran : each.ran) into.write(ran);
    }

    private static void collect(Work work, Set<Work> into) {
        if (into.add(work)) for (Work used : work.used) collect(used, into);
    }

    private void share() {
        byte[] ran = taken.get();
        for (Work work : open) work.ran.add(ran);
    }
}

package com.typewritermc.buildlogic.recorder;

import java.io.BufferedOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.jacoco.agent.rt.RT;
import org.junit.platform.engine.TestExecutionResult;
import org.junit.platform.engine.UniqueId.Segment;
import org.junit.platform.launcher.TestExecutionListener;
import org.junit.platform.launcher.TestIdentifier;

/**
 * Writes what each top level suite ran, one file per suite, by emptying the JaCoCo agent before the suite and reading it
 * after. One process records a whole group, where a process per suite would start and warm up again for each of them.
 */
public final class SuiteRecorder implements TestExecutionListener {
    /** Found by name from `sharedBySuites` in the test kit, which tells it what suites share. */
    public static final RecordedWork WORK = new RecordedWork(() -> RT.getAgent().getExecutionData(true));

    private final Path into = Path.of(System.getProperty("typewriter.record.into"));
    private RecordedWork.Work running;

    @Override
    public synchronized void executionStarted(TestIdentifier test) {
        if (suite(test) != null) running = WORK.beginSuite();
    }

    @Override
    public synchronized void executionFinished(TestIdentifier test, TestExecutionResult result) {
        String suite = suite(test);
        if (suite == null) return;
        WORK.end(running);
        try {
            Files.createDirectories(into);
            try (OutputStream file = new BufferedOutputStream(Files.newOutputStream(into.resolve(suite + ".exec")))) {
                WORK.write(running, file);
            }
        } catch (IOException failure) {
            throw new UncheckedIOException(failure);
        }
    }

    /** The name of the top level suite [test] is, or null: testBalloon names it right below the engine. */
    private static String suite(TestIdentifier test) {
        List<Segment> path = test.getUniqueIdObject().getSegments();
        return path.size() == 2 && path.get(1).getType().equals("suite") ? path.get(1).getValue() : null;
    }
}

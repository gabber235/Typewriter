package com.typewritermc.buildlogic.recorder;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.jacoco.agent.rt.IAgent;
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
    private final IAgent agent = RT.getAgent();
    private final Path into = Path.of(System.getProperty("typewriter.record.into"));
    private String running;

    @Override
    public synchronized void executionStarted(TestIdentifier test) {
        String suite = suite(test);
        if (suite == null) return;
        if (running != null) throw new IllegalStateException(suite + " started before " + running + " ended, so their lines would mix");
        running = suite;
        agent.reset();
    }

    @Override
    public synchronized void executionFinished(TestIdentifier test, TestExecutionResult result) {
        String suite = suite(test);
        if (suite == null) return;
        try {
            Files.createDirectories(into);
            Files.write(into.resolve(suite + ".exec"), agent.getExecutionData(true));
        } catch (IOException failure) {
            throw new UncheckedIOException(failure);
        }
        running = null;
    }

    /** The name of the top level suite [test] is, or null: testBalloon names it right below the engine. */
    private static String suite(TestIdentifier test) {
        List<Segment> path = test.getUniqueIdObject().getSegments();
        return path.size() == 2 && path.get(1).getType().equals("suite") ? path.get(1).getValue() : null;
    }
}

package com.typewritermc.playtest.plugin;

import java.io.BufferedWriter;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.function.Consumer;
import java.util.stream.Collectors;

/**
 * The work ledger's records as JSON lines in a file, one record a line, in the order the ledger made them. The ledger
 * hands each record over under its lock, often on the main thread, so a writer thread of its own writes them: no
 * record waits on the disk. Closing writes every record handed over before it.
 */
final class WorkRecordFile implements Consumer<WorkLedger.Record>, AutoCloseable {
    private static final WorkLedger.Record CLOSED = new WorkLedger.Record(WorkLedger.Record.Kind.NOTE, 0, "", null, -1, -1, 0);

    private final LinkedBlockingQueue<WorkLedger.Record> queue = new LinkedBlockingQueue<>();
    private final Thread writer;

    private WorkRecordFile(BufferedWriter out) {
        writer = new Thread(() -> write(out), "playtest-work-records");
        writer.setDaemon(true);
        writer.start();
    }

    /** Records into [file], which it empties first. */
    static WorkRecordFile open(Path file) {
        try {
            return new WorkRecordFile(Files.newBufferedWriter(file, StandardCharsets.UTF_8));
        } catch (IOException failed) {
            throw new UncheckedIOException(failed);
        }
    }

    @Override
    public void accept(WorkLedger.Record record) {
        queue.add(record);
    }

    @Override
    public void close() throws InterruptedException {
        queue.add(CLOSED);
        writer.join();
    }

    private void write(BufferedWriter out) {
        try (out) {
            List<WorkLedger.Record> due = new ArrayList<>();
            while (true) {
                due.add(queue.take());
                queue.drainTo(due);
                for (WorkLedger.Record record : due) {
                    if (record == CLOSED) return;
                    out.write(line(record));
                    out.newLine();
                }
                due.clear();
                // Flushed whenever the queue runs dry, so a Paper that dies keeps what it recorded.
                out.flush();
            }
        } catch (IOException | InterruptedException stopped) {
            // A Paper that stops records nothing more.
        }
    }

    private static String line(WorkLedger.Record record) {
        String players = record.players() == null
                ? "null"
                : record.players().stream().map(UUID::toString).sorted().map(WorkRecordFile::quoted).collect(Collectors.joining(",", "[", "]"));
        return "{\"kind\":" + quoted(record.kind().name())
                + ",\"id\":" + record.id()
                + ",\"name\":" + quoted(record.name())
                + ",\"players\":" + players
                + ",\"running\":" + record.running()
                + ",\"lastEnded\":" + record.lastEnded()
                + ",\"nanos\":" + record.nanos()
                + "}";
    }

    private static String quoted(String text) {
        StringBuilder quoted = new StringBuilder("\"");
        for (char c : text.toCharArray()) {
            switch (c) {
                case '"' -> quoted.append("\\\"");
                case '\\' -> quoted.append("\\\\");
                default -> {
                    if (c < 0x20) quoted.append(String.format("\\u%04x", (int) c));
                    else quoted.append(c);
                }
            }
        }
        return quoted.append('"').toString();
    }
}

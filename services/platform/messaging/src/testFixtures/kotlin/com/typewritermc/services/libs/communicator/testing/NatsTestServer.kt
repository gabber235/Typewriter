package com.typewritermc.services.libs.communicator.testing

import java.io.BufferedReader
import java.net.URI
import java.nio.file.Files
import java.nio.file.Path
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import kotlin.concurrent.thread
import kotlin.io.path.deleteRecursively
import kotlin.io.path.writeText

/**
 * A real nats-server process for tests that need what only the broker enforces: permissions, max_payload, queue
 * groups. Every test run starts its own, so no test depends on a broker someone else started.
 *
 * The server is the pinned binary devenv names in `NATS_SERVER_BIN`, the one the backend broker fixture starts too.
 * [start] runs [config] on a random loopback client port, which overrides the config's own `port`; close stops the
 * process and removes its state.
 */
class NatsTestServer private constructor(
    private var running: Running,
    private val state: Path,
) : AutoCloseable {
    /** The client URL, such as `nats://127.0.0.1:53124`; a [restart] keeps it. */
    val url: String = running.url

    /** How many subscriptions the server holds for all its connected clients together. */
    fun subscriptions(): Int =
        URI("${running.monitor}/connz")
            .toURL()
            .readText()
            .let(CONNECTION_SUBSCRIPTIONS::findAll)
            .sumOf { it.groupValues[1].toInt() }

    /** Stops the server, which breaks every connection, and starts it again on the same address and state. */
    fun restart() {
        running.stop()
        running = run(state, URI(url).port)
    }

    @OptIn(kotlin.io.path.ExperimentalPathApi::class)
    override fun close() {
        running.stop()
        state.deleteRecursively()
    }

    /** One run of the server process, with the addresses it announced for clients and for its HTTP monitor. */
    private class Running(
        val url: String,
        val monitor: String,
        private val process: Process,
    ) {
        fun stop() {
            process.destroy()
            if (!process.waitFor(STOP_TIMEOUT_SECONDS, TimeUnit.SECONDS)) process.destroyForcibly().waitFor()
        }
    }

    private class Addresses(
        val url: String,
        val monitor: String,
    )

    companion object {
        /** Starts a server on [config], a nats-server configuration file's text, and waits until it accepts clients. */
        fun start(config: String = ""): NatsTestServer = start { config }

        /** Starts a server with JetStream, its store inside the server's own state, for key value buckets and streams. */
        fun startWithJetStream(): NatsTestServer = start { state -> "jetstream { store_dir: \"${state.resolve("jetstream")}\" }\n" }

        private fun start(config: (state: Path) -> String): NatsTestServer {
            val state = Files.createTempDirectory("nats-test-server")
            state.resolve(CONFIG_FILE).writeText(config(state))
            return NatsTestServer(run(state, RANDOM_PORT), state)
        }

        private fun run(
            state: Path,
            port: Int,
        ): Running {
            val file = state.resolve(CONFIG_FILE)
            val binary = System.getenv("NATS_SERVER_BIN") ?: "nats-server"
            val process =
                ProcessBuilder(
                    binary,
                    "--config",
                    file.toString(),
                    "--addr",
                    "127.0.0.1",
                    "--port",
                    "$port",
                    "--http_port",
                    "$RANDOM_PORT",
                )
                    .redirectOutput(ProcessBuilder.Redirect.DISCARD)
                    .start()
            val ready = CompletableFuture<Addresses>()
            thread(isDaemon = true, name = "nats-test-server-log") { process.errorStream.bufferedReader().announceReady(ready) }
            val addresses =
                try {
                    ready.get(STARTUP_TIMEOUT_SECONDS, TimeUnit.SECONDS)
                } catch (timeout: TimeoutException) {
                    process.destroyForcibly()
                    throw IllegalStateException("$binary did not become ready within $STARTUP_TIMEOUT_SECONDS seconds", timeout)
                }
            return Running(addresses.url, addresses.monitor, process)
        }

        /**
         * Completes [ready] with the addresses once the server logs that it is ready, or fails it with the log when
         * the server exits first; then keeps draining, so the server never blocks on a full pipe.
         */
        private fun BufferedReader.announceReady(ready: CompletableFuture<Addresses>) {
            val log = mutableListOf<String>()
            var url: String? = null
            var monitor: String? = null
            for (line in lineSequence()) {
                if (ready.isDone) continue
                log += line
                line.substringAfter("Listening for client connections on ", "").takeIf { it.isNotBlank() }?.let {
                    url = "nats://${it.trim()}"
                }
                line.substringAfter("Starting http monitor on ", "").takeIf { it.isNotBlank() }?.let {
                    monitor = "http://${it.trim()}"
                }
                if ("Server is ready" in line) {
                    val client = url
                    val http = monitor
                    if (client != null && http != null) {
                        ready.complete(Addresses(client, http))
                    } else {
                        ready.completeExceptionally(IllegalStateException("nats-server was ready without its addresses: $log"))
                    }
                }
            }
            ready.completeExceptionally(IllegalStateException("nats-server exited before it was ready: ${log.joinToString(" | ")}"))
        }

        /** One connection's own count in the monitor's connection list. */
        private val CONNECTION_SUBSCRIPTIONS = Regex("\"subscriptions\":\\s*(\\d+)")

        private const val CONFIG_FILE = "nats.conf"

        /** Lets the server choose a free port. */
        private const val RANDOM_PORT = -1

        private const val STARTUP_TIMEOUT_SECONDS = 10L
        private const val STOP_TIMEOUT_SECONDS = 5L
    }
}

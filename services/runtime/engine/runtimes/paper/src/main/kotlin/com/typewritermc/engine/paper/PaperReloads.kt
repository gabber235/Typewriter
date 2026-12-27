package com.typewritermc.engine.paper

import io.papermc.paper.event.server.ServerResourcesReloadedEvent
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.update
import org.bukkit.event.EventPriority
import org.bukkit.event.server.ServerLoadEvent
import org.bukkit.plugin.Plugin
import java.util.logging.Logger
import kotlin.time.measureTimedValue

/**
 * Calls [handle] on the main thread each time the server loaded its data packs and plugins anew, while the server still
 * raises the event for it, until the returned handle closes.
 */
internal fun PaperEvents.onReload(handle: () -> Unit): AutoCloseable {
    val listeners =
        listOf(
            listen(ServerLoadEvent::class, EventPriority.MONITOR) { handle() },
            listen(ServerResourcesReloadedEvent::class, EventPriority.MONITOR) { handle() },
        )
    return AutoCloseable { listeners.forEach(AutoCloseable::close) }
}

/**
 * What [read] gives now, and again each time the server loaded its data packs and plugins anew and that made a difference.
 * [read] takes its last look at the server on the main thread. The log says how long reading [what] took.
 */
internal fun <T> PaperEvents.afterEachReload(
    what: String,
    read: suspend () -> T,
): Flow<T> =
    flow {
        val reloads = MutableStateFlow(0)
        // Listening starts before the first read, so no reload falls between them.
        val listening = onReload { reloads.update(Int::inc) }
        try {
            emitAll(
                reloads.settled {
                    val (found, took) = measureTimedValue { read() }
                    log.info("Reading every $what of this server took $took.")
                    found
                },
            )
        } finally {
            listening.close()
        }
    }.distinctUntilChanged()

private val log: Logger = Logger.getLogger("com.typewritermc.engine.paper.PaperReloads")

/** What [read] gives after each of these reloads, without what it read while another one came. */
internal fun <T> StateFlow<Int>.settled(read: suspend () -> T): Flow<T> {
    val reloads = this
    return flow {
        reloads.collect { reload ->
            val found = read()
            if (reloads.value == reload) emit(found)
        }
    }
}

/** What [read] gives for each of [all], [atOnce] in one tick, so reading a whole registry never holds up the server. */
internal suspend fun <T, R> Plugin.readEach(
    atOnce: Int,
    all: () -> Iterable<T>,
    read: (T) -> R,
): List<R> = onMainThread { all().toList() }.chunked(atOnce).flatMap { some -> onMainThread { some.map(read) } }

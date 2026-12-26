package com.typewritermc.testing.oldestpaper

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.events.EnginePart
import org.bukkit.plugin.Plugin
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption
import kotlin.io.path.exists
import kotlin.io.path.writeText

/**
 * Checks Typewriter on the server its engine runs on, writes what it found to the file [REPORT_FILE] names and stops the
 * server. That the engine built this part already proves that the plugin and the engine load there; the backend must also
 * report the engine active, which the stack's binder marks with the file [ACTIVE_FILE] names.
 */
class ChecksOldestPaper(
    private val plugin: Plugin,
    private val items: PaperItems,
) : EnginePart,
    RuntimeRegistrar {
    context(scope: RuntimeScope)
    override suspend fun register() {
        val report = Path.of(variable(REPORT_FILE))
        val active = "Typewriter's engine is active on Paper ${plugin.server.minecraftVersion}"
        val run = CheckRun(itemChecks(items), active, Path.of(variable(ACTIVE_FILE)))
        val task =
            plugin.server.scheduler.runTaskTimer(
                plugin,
                Runnable {
                    run.tick()?.let { checked ->
                        write(report, checked.report())
                        plugin.server.shutdown()
                    }
                },
                1L,
                1L,
            )
        scope.own(AutoCloseable { task.cancel() })
    }

    /** The reader never sees half a report. */
    private fun write(
        report: Path,
        text: String,
    ) {
        val partial = report.resolveSibling("${report.fileName}.partial")
        partial.writeText(text)
        Files.move(partial, report, StandardCopyOption.ATOMIC_MOVE)
    }

    private fun variable(name: String): String =
        checkNotNull(System.getenv(name)) { "$name is not set: only `runOldestPaper` runs this extension" }
}

/** Runs [checks] a few items a tick, as the server has over a thousand types, then waits for [activeFile]. Main thread only. */
private class CheckRun(
    checks: List<ItemCheck>,
    private val active: String,
    private val activeFile: Path,
) {
    private val left = ArrayDeque(checks.map { it.name to it.steps.iterator() })
    private val problems = mutableListOf<String>()
    private val checked = mutableListOf<Checked>()
    private var waited = 0
    private var given = false

    /** Goes on for one tick. Gives every check once, in the tick the last one ends. */
    fun tick(): List<Checked>? {
        if (given) return null
        repeat(STEPS_A_TICK) {
            val (name, steps) = left.firstOrNull() ?: return activation()
            if (steps.hasNext()) {
                steps.next()?.let { problems += it }
            } else {
                checked += Checked(name, problems.toList())
                problems.clear()
                left.removeFirst()
            }
        }
        return null
    }

    private fun activation(): List<Checked>? {
        waited++
        val late = waited > ACTIVE_TICKS
        if (!activeFile.exists() && !late) return null
        given = true
        val missing = if (late) listOf("the backend did not report it within ${ACTIVE_TICKS / TICKS_A_SECOND} s") else emptyList()
        return checked + Checked(active, missing)
    }
}

private const val REPORT_FILE = "TYPEWRITER_OLDEST_PAPER_REPORT"
private const val ACTIVE_FILE = "TYPEWRITER_OLDEST_PAPER_ACTIVE"
private const val STEPS_A_TICK = 25
private const val TICKS_A_SECOND = 20
private const val ACTIVE_TICKS = 120 * TICKS_A_SECOND

package com.typewritermc.engine.stored

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.identity.Engine
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.stored.BeginEngineRun
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Reporter
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Submissions
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.takeWhile
import kotlinx.coroutines.launch
import java.util.logging.Level
import java.util.logging.Logger

/** What [ServerReports] needs of the realm that keeps the reports. */
internal class ReportRealm(
    /** The lifetime the realm gave the engine, and null while it has none. */
    val lifetimes: Flow<String?>,
    /** Whether the realm can be reached and its answers are current. */
    val ready: Flow<Boolean>,
    val submissions: Submissions,
    /** The run that reports for the engine now, read from the realm, or null when none does. */
    val currentRun: suspend () -> String?,
)

/**
 * Stores what every [Reporter] of this engine says, as this [run] of the engine. It starts once the realm admitted the
 * engine, and starts over when the realm gives the engine a new lifetime, because the old one's reports ended with it.
 * While the realm is away only the newest report of each reporter waits. A report is work for no player, so nobody waits
 * for a large one, while the host still does before a reload.
 *
 * Each activation looks once which run it takes over from, and never again. A run that is refused because another began
 * since then stays silent, because looking again would let an old run push out the newer one it lost to.
 */
internal class ServerReports(
    private val engine: Engine,
    private val run: String,
    private val realm: ReportRealm,
    private val reporters: List<Reporter<*>>,
) : RuntimeRegistrar {
    context(scope: RuntimeScope)
    override suspend fun register() {
        if (reporters.isEmpty()) return
        scope.coroutineScope.launch(WorkSubjects(emptySet())) {
            var found: Predecessor? = null
            realm.lifetimes.collectLatest { lifetime ->
                if (lifetime == null) return@collectLatest
                realm.ready.first { it }
                val predecessor = found ?: Predecessor(lifetime, realm.currentRun()).also { found = it }
                report(after = predecessor.runIn(lifetime))
            }
        }
    }

    private suspend fun report(after: String?) =
        coroutineScope {
            if (begin(after)) reporters.forEach { launch { follow(it) } }
        }

    /** Whether the realm let this run take over from [after]. A refusal is final for this lifetime, whatever its reason. */
    private suspend fun begin(after: String?): Boolean {
        realm.ready.first { it }
        val refused = realm.submissions.submit(BeginEngineRun(engine, run, after)) as? Refused ?: return true
        log.warning("This run of the server does not report, because the realm refused it: ${refused.message}")
        return false
    }

    // A reporter is extension code. Its failure must not end the reports of the others.
    @Suppress("TooGenericExceptionCaught")
    private suspend fun <R : ServerReport> follow(reporter: Reporter<R>) {
        try {
            reporter
                .reports(engine)
                .conflate()
                .map { store(reporter.write(it, run)) }
                .takeWhile { it }
                .collect()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            log.log(Level.WARNING, "${reporter.javaClass.name} failed, so its last report stays until the engine reloads", failure)
        }
    }

    /**
     * Whether the realm stored [write]. A refusal is final for this lifetime: another run took over, or the realm
     * cannot hold the write. The wait for the realm comes first, so an engine that is offline has no work in flight.
     */
    private suspend fun store(write: GuardedWrite): Boolean {
        realm.ready.first { it }
        val refused = realm.submissions.submit(write) as? Refused ?: return true
        log.warning("A report of this server was refused, so its reporter stops: ${refused.message}")
        return false
    }

    private companion object {
        val log: Logger = Logger.getLogger(ServerReports::class.java.name)
    }
}

/** The [run] an activation found when it first looked, in the [lifetime] the realm had given the engine then. */
private class Predecessor(
    private val lifetime: String,
    private val run: String?,
) {
    /** Whom to take over from in [current]. Every run ended with the lifetime it began in, so a later one has nobody. */
    fun runIn(current: String): String? = run.takeIf { current == lifetime }
}

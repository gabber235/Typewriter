package com.typewritermc.stored

import com.typewritermc.events.EnginePart
import com.typewritermc.identity.Engine
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterType
import kotlinx.coroutines.flow.Flow

/**
 * Everything one server has of one kind, such as its worlds with their heights. [engine] is its only key, so a new
 * report replaces the whole one before it, and what the server lost is gone. It stays while the server is offline, and
 * ends when the engine leaves the topology. The realm lets only [engine] itself write it, whatever a transaction does.
 * One larger than [LARGEST_REPORT_BYTES] is refused whole, so it never holds only a part.
 *
 * ```kotlin
 * @TypewriterType(id = "…")
 * data class Skills(@Key override val engine: Engine, val levels: Map<Skill, Int>) : ServerReport
 *
 * @Transaction
 * context(tx: GuardedTransaction)
 * fun reportSkills(report: Skills, run: String) = tx.replace(skills(report.engine), report, run)
 * ```
 */
@TypewriterRecordContract
interface ServerReport : Stored {
    val engine: Engine
}

/**
 * Reports what this server has. It belongs in the part of an extension for the platform or plugin that knows it, so an
 * engine without that platform reports nothing.
 */
interface Reporter<R : ServerReport> : EnginePart {
    /**
     * The report of [engine] now, and again after each change. Each one is complete: while something is still unknown,
     * emit nothing. A report nobody stored yet may be skipped when a newer one follows. The engine collects it anew
     * with each activation, and also when the realm lost what it stored.
     */
    fun reports(engine: Engine): Flow<R>

    /** The transaction that stores [report] with [replace], for the engine run [run]. */
    fun write(
        report: R,
        run: String,
    ): GuardedWrite
}

/** The run of [engine] whose reports count. */
@TypewriterType(id = "c1f0b7e2d94a4c58963e7ad20b5f8e14")
data class EngineRun(
    @Key override val engine: Engine,
    val run: String,
) : ServerReport

/**
 * From now on only [run] reports for [engine]. An engine stores this once for each activation, before any report. It
 * takes over from [after], the run it found, or null when it found none. When another run began since then it is refused
 * with [SUPERSEDED_RUN], so a late one never pushes out the run that is alive.
 */
@Transaction
context(tx: GuardedTransaction)
fun beginEngineRun(
    engine: Engine,
    run: String,
    after: String?,
) {
    val current = tx.read(engineRun(engine))?.run
    tx.require(current == after || current == run, SUPERSEDED_RUN)
    tx.set(engineRun(engine), EngineRun(engine, run))
}

/** Puts [report] in [place] instead of the one before it, or refuses with [SUPERSEDED_RUN] when [run] is not the engine's run. */
fun <R : ServerReport> GuardedTransaction.replace(
    place: Settable<R>,
    report: R,
    run: String,
) {
    require(read(engineRun(report.engine))?.run == run, SUPERSEDED_RUN)
    set(place, report)
}

/**
 * The most one encoded report can be. The realm hands an engine several rows in one answer of at most 32 MiB, so two of
 * these fit beside everything else it reads.
 */
const val LARGEST_REPORT_BYTES = 8 * 1024 * 1024

const val SUPERSEDED_RUN = "Another run of this engine reports for it now"

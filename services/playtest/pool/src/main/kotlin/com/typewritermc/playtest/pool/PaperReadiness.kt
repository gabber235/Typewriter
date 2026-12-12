package com.typewritermc.playtest.pool

import java.nio.file.Path
import kotlin.io.path.exists

/**
 * Whether the Paper the pool runs is ready to serve attempts: every file in [awaited] exists, each named by what it
 * means, such as the file the stack writes once the backend reports Typewriter's engine on that Paper active. Until
 * then the pool lets no player join it, so no attempt runs while what the Paper hosts still starts. A Paper not ready
 * [LIMIT_NANOS] after it connected to the pool is reported with what it still awaited.
 */
internal class PaperReadiness(
    private val awaited: Map<String, Path>,
) {
    /** No [failure] when the Paper is ready, or what it still awaited when its limit ran out. */
    data class Verdict(
        val failure: String?,
    )

    /**
     * Null while the Paper, connected to the pool [waitedNanos] ago, is not ready and may still become so; otherwise the
     * verdict.
     */
    fun verdict(waitedNanos: Long): Verdict? {
        val missing = awaited.filterValues { !it.exists() }
        if (missing.isEmpty()) return Verdict(null)
        if (waitedNanos < LIMIT_NANOS) return null
        val what = missing.entries.joinToString(", and ") { (meaning, file) -> "$meaning ($file)" }
        return Verdict("it still awaited, ${LIMIT_NANOS / 1_000_000_000L} s after it connected to the pool, $what")
    }

    companion object {
        /** How long a Paper may take to become ready, counted from its connection to the pool. */
        const val LIMIT_NANOS = 60_000_000_000L
    }
}

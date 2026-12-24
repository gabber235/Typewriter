package com.typewritermc.evidence

import com.typewritermc.events.EnginePart
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Session
import com.typewritermc.types.TypewriterType
import skirout.editor.v1.evidence.EvidenceCursor

/**
 * Who may read evidence. Having the X-ray grants nothing: every part is asked again for each read, and each must permit
 * it. Without a part, or when a check fails, nobody may. A check that cannot tell must return false.
 */
interface InspectionAccess : EnginePart {
    suspend fun permits(request: InspectionRequest): Boolean
}

/** [viewer] asks to read the evidence of [lane]. */
data class InspectionRequest(
    val viewer: Session,
    val lane: EvidenceLane,
)

/**
 * The evidence of this engine. A permitted read keeps detailed recording of its lane on for a short while, so a viewer
 * reads again before [EvidencePage.expires]. Reading runs no rule, formula or query of the game.
 *
 * The caller vouches for the viewer: it must be a session it verified.
 */
interface Inspections {
    /** The records of [lane] after [after], or from the oldest one kept. A page has at most [limit]. */
    suspend fun read(
        viewer: Session,
        lane: EvidenceLane,
        after: EvidenceCursor? = null,
        limit: Int = MOST_RECORDS,
    ): InspectionAnswer

    companion object {
        const val MOST_RECORDS: Int = 200
    }
}

sealed interface InspectionAnswer {
    data class Page(
        val page: EvidencePage,
        /** The open inspection, for following it. It says nothing about who inspects whom, so keep that to yourself. */
        val inspection: Inspection,
    ) : InspectionAnswer

    /** The viewer may not read this lane now. What was recorded for them is gone. */
    data object NotPermitted : InspectionAnswer

    /** Too many lanes are inspected on this engine, or by this viewer. */
    data object Saturated : InspectionAnswer
}

/** One open inspection, under a random id that names neither the viewer nor the player. */
@TypewriterType(id = INSPECTION_TYPE_ID)
data class Inspection(
    val id: String,
) : Identity {
    init {
        require(id.isNotBlank()) { "An inspection id is not blank." }
    }
}

const val INSPECTION_TYPE_ID = "7c1e5b0a4f6d4d1e9a2b83c5f07d6e14"

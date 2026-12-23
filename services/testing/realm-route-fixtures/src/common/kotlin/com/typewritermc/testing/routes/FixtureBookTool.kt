package com.typewritermc.testing.routes

import com.typewritermc.authoring.EditOutcome
import com.typewritermc.authoring.RealmAuthoring
import com.typewritermc.authoring.draft
import com.typewritermc.authoring.orNull
import com.typewritermc.events.EnginePart
import com.typewritermc.identity.PrincipalId
import com.typewritermc.library.BookDraftType
import skirout.kernel.v1.resource_id.ResourceId

/** Whoever holds a [FixtureBookTool]; an engine that stages the tool brings one. */
interface FixtureToolbox {
    fun opened(tool: FixtureBookTool)
}

/** A tool on saved books, written the way any extension writes one: the engine injects the authoring it works through. */
class FixtureBookTool(
    private val authoring: RealmAuthoring,
    toolbox: FixtureToolbox,
) : EnginePart {
    init {
        toolbox.opened(this)
    }

    /** Names [to] what [from] is named when the gesture starts, for [by]; [holding] runs between the grab and the release. */
    suspend fun copyTitle(
        from: ResourceId,
        to: ResourceId,
        by: PrincipalId,
        holding: suspend () -> Unit = {},
    ): EditOutcome<String> {
        val gesture = authoring.read(setOf(from, to)).reads()
        val title =
            context(gesture) {
                checkNotNull(
                    BookDraftType
                        .draft(from)
                        .orNull()
                        ?.title
                        ?.orNull(),
                ) { "$from has no title" }
            }
        holding()
        return authoring.edit(gesture, initiatedBy = by) {
            checkNotNull(BookDraftType.draft(to).orNull()) { "$to is gone" }.setTitle(title)
            title
        }
    }
}

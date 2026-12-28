package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.refuse
import com.typewritermc.engine.minecraft.player.ActionResult
import com.typewritermc.events.Triggered

/** Goes on when the action was done, and through the refused links when it was not. */
internal suspend fun Triggered<ActionEntry>.conclude(result: ActionResult) =
    when (result) {
        ActionResult.Done -> complete()
        is ActionResult.Refused -> refuse(result.message)
    }

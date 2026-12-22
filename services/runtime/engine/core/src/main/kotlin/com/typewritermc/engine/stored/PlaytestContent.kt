package com.typewritermc.engine.stored

import com.typewritermc.identity.Protagonist
import com.typewritermc.stored.Key
import com.typewritermc.stored.Stored
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.WriteContext
import com.typewritermc.types.TypewriterType

/** A playtest attempt selects one published book. Resetting its protagonist clears the selection. */
@TypewriterType(id = "bd69f4c15997447c83a5244b3b634e69")
data class PlaytestContent(
    @Key val player: Protagonist,
    val content: String,
) : Stored

@Transaction
context(tx: WriteContext)
fun selectPlaytestContent(
    player: Protagonist,
    content: String,
) {
    tx.set(playtestContent(player), PlaytestContent(player, content))
}

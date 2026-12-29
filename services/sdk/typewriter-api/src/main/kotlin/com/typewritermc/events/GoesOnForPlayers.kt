package com.typewritermc.events

import com.typewritermc.elements.Entry
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist

/**
 * An entry that goes on once for each player of a list. That way runs on the server its player is on, so it ends for one who
 * is offline. The editor warns when the list can have such players.
 */
interface GoesOnForPlayers : Entry {
    val who: Var<List<Protagonist>, InteractionContext>
}

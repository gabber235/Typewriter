package com.typewritermc.testing.gamebridge

import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.WriteContext

/** Selects one shared test book using an ordinary per-player stored variable. */
@Transaction
context(tx: WriteContext)
fun selectPlaytestGate(
    player: Protagonist,
    gate: ResourceIdentity<Variable<Protagonist, Boolean>>,
    selected: Boolean,
) {
    tx.set(variableValue(gate, player), selected)
}

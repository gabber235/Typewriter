package com.typewritermc.extensions.conformance

import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.types.TypewriterType

/** What a ticket plugin would offer: its own form of [Item], built from a [ticket] and a [level], with no component. */
@TypewriterType(id = "01a2ad8ff63b79c584af0683825e9f17")
data class TicketItem(
    val ticket: String,
    val level: Int,
    override val amount: Int = 1,
) : Item {
    override fun withAmount(amount: Int): TicketItem = copy(amount = amount)
}

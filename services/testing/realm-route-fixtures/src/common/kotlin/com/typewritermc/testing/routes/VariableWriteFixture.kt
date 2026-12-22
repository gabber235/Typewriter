package com.typewritermc.testing.routes

import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.WriteContext

/** Buys one of [goods] for [price] from [purse], without asking whether the purse covers it. */
@Transaction
context(tx: WriteContext)
fun buyFixture(
    purse: ResourceIdentity<Variable<Unit, Int>>,
    goods: ResourceIdentity<Variable<Unit, Int>>,
    price: Int,
) {
    val owned = variableValue(goods, Unit)
    val balance = variableValue(purse, Unit)
    tx.set(owned, (tx.read(owned) ?: 0) + 1)
    tx.set(balance, (tx.read(balance) ?: 0) - price)
}

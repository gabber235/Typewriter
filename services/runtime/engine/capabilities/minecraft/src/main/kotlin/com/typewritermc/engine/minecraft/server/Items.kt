package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.stored.Reported

/** The item types each server has. */
object Items : Reported<ItemType, ItemReport, ItemFacts>(
    key = ItemType::class,
    report = ItemReport::class,
    fact = ItemFacts::class,
    label = ItemType.label,
    named = ItemType::key,
    facts = { report -> report.facts().mapValues { (_, defaults) -> defaults.toFacts() } },
    written = { ItemType.of(it) },
    describe = { facts -> facts.maxStack?.let { "at most $it in a stack" } ?: "unknown stack size" },
)

@TypewriterDynamicProvider
object ItemReports : DynamicProvider {
    override fun Dynamics.register() {
        reported(Items)
    }
}

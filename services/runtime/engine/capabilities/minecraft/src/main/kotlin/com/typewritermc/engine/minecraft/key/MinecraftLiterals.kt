package com.typewritermc.engine.minecraft.key

import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider

/** Lets formulas write out a key of every kind, such as `minecraft.block.diamond_ore`. */
@TypewriterDynamicProvider
object MinecraftLiterals : DynamicProvider {
    override fun Dynamics.register() {
        MinecraftKeys.all.forEach { literal(it) }
    }

    private fun <K : Any> Dynamics.literal(kind: KeyKind<K>) = literals("minecraft", kind.literal, kind.type) { kind.of(it) }
}

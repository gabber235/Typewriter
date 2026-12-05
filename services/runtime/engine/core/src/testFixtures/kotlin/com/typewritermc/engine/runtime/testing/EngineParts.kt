package com.typewritermc.engine.runtime.testing

import com.typewritermc.events.EnginePart
import com.typewritermc.events.EnginePartDependencies
import com.typewritermc.events.EnginePartProvider
import kotlin.reflect.KClass

/**
 * A provider of the ready built [part], as KSP generates one for a real engine part: the engine asks for it by each of
 * [binds], and building it asks the engine for [needs] first, as a constructor parameter of that type would.
 */
fun provided(
    part: EnginePart,
    binds: List<KClass<*>>,
    needs: KClass<*>? = null,
): EnginePartProvider =
    object : EnginePartProvider {
        override val type: KClass<out EnginePart> = part::class
        override val binds: List<KClass<*>> = binds + EnginePart::class

        override fun create(dependencies: EnginePartDependencies): EnginePart {
            needs?.let { dependencies.get(it) }
            return part
        }
    }

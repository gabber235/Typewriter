package com.typewritermc.live

import com.typewritermc.authoring.TypedPath
import com.typewritermc.formula.Var
import com.typewritermc.identity.Identity
import com.typewritermc.stored.Key
import com.typewritermc.types.Resource
import skirout.editor.v1.type_catalog.ValuePath

/**
 * What [subject] is made to show of [G] now, which an extension applies. That is each player, or the engine for a
 * [com.typewritermc.game.GameValue] without a player among its keys. It has no value while nothing changes that, so the
 * game says it again. Handlers hear that it ended half a second late, so that whatever takes over meanwhile only changes it.
 *
 * For a [com.typewritermc.game.GameValue] it is what the overrides in force make of it, and [T] is the type that holds, or
 * [ShownByKey] when there are several of it.
 * For a kind of entry with fields of its own it is what the most important one in force says, and [T] is [ShownFields].
 *
 * ```kotlin
 * @Rule
 * suspend fun Added<Shown<PlayerWeather, Weather>>.show(player: HasOwnWorld) = player.showWeather(value.value)
 * ```
 */
data class Shown<G : Resource, T : Any>(
    @Key val subject: Identity,
    val value: T,
) : Live

/** What each field of an entry gives that a formula can fill in. */
data class ShownFields(
    private val values: Map<ValuePath, Any?>,
) {
    @Suppress("UNCHECKED_CAST")
    operator fun <T> get(field: TypedPath<*, out Var<T, *>>): T = values[field.path] as T
}

/**
 * What overrides make of a [com.typewritermc.game.GameValue] that there are several of, by the key that tells them
 * apart, such as the slot of a hotbar. It only has those that one changes.
 */
data class ShownByKey(
    val values: Map<Any, Any?>,
)

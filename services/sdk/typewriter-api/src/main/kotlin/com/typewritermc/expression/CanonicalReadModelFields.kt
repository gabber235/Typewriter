package com.typewritermc.expression

import com.typewritermc.types.Color
import com.typewritermc.types.Icon
import skirout.editor.v1.catalog.PublishedType
import skirout.editor.v1.catalog.ResourceAppearance
import skirout.editor.v1.catalog.TypeDisplay
import skirout.editor.v1.catalog.XRaySight

// Typed field reads on read model expressions, keyed by their Skir field names. A read model value is projected from
// a complete Skir value, so reading a field of a present value keeps the receiver's missing policy.

/** The display metadata of a published type. */
@get:JvmName("publishedTypeDisplay")
val <M : MissingPolicy> Expr<out PublishedType, M>.display: Expr<TypeDisplay, M> get() = readField("display")

@get:JvmName("typeDisplayName")
val <M : MissingPolicy> Expr<out TypeDisplay, M>.name: Expr<String, M> get() = readField("name")

@get:JvmName("typeDisplayDescription")
val <M : MissingPolicy> Expr<out TypeDisplay, M>.description: Expr<String, M> get() = readField("description")

@get:JvmName("typeDisplayIcon")
val <M : MissingPolicy> Expr<out TypeDisplay, M>.icon: Expr<Icon, M> get() = readField("icon")

@get:JvmName("typeDisplayColor")
val <M : MissingPolicy> Expr<out TypeDisplay, M>.color: Expr<Color, M> get() = readField("color")

/** The evaluated label of a resource. */
@get:JvmName("resourceAppearanceLabel")
val <M : MissingPolicy> Expr<out ResourceAppearance, M>.label: Expr<String, M> get() = readField("label")

@get:JvmName("resourceAppearanceAccent")
val <M : MissingPolicy> Expr<out ResourceAppearance, M>.accent: Expr<Color, M> get() = readField("accent")

@get:JvmName("resourceAppearanceIcon")
val <M : MissingPolicy> Expr<out ResourceAppearance, M>.icon: Expr<Icon, M> get() = readField("icon")

/** What a resource is called by its type, such as the event that an entry about events is for. */
@get:JvmName("resourceAppearanceKind")
val <M : MissingPolicy> Expr<out ResourceAppearance, M>.kind: Expr<String, M> get() = readField("kind")

/** What the player of an X-ray is called. */
@get:JvmName("xraySightPlayer")
val <M : MissingPolicy> Expr<out XRaySight, M>.player: Expr<String, M> get() = readField("player")

/** What came to a resource in an X-ray, or empty for what is so now. */
@get:JvmName("xraySightEvent")
val <M : MissingPolicy> Expr<out XRaySight, M>.event: Expr<String, M> get() = readField("event")

@get:JvmName("xraySightFailed")
val <M : MissingPolicy> Expr<out XRaySight, M>.failed: Expr<Boolean, M> get() = readField("failed")

/** What the game tells that it came to for the player, or empty. */
@get:JvmName("xraySightOutcome")
val <M : MissingPolicy> Expr<out XRaySight, M>.outcome: Expr<String, M> get() = readField("outcome")

@Suppress("UNCHECKED_CAST")
private fun <V, M : MissingPolicy> Expr<*, M>.readField(key: String): Expr<V, M> = field<V>(key) as Expr<V, M>

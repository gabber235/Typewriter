package com.typewritermc.expression

import com.typewritermc.types.Color
import com.typewritermc.types.Icon
import skirout.editor.v1.catalog.PublishedType
import skirout.editor.v1.catalog.ResourceAppearance
import skirout.editor.v1.catalog.TypeDisplay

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

/** What people read as the name of a resource: "In the harbour" for `in_the_harbour`. */
@get:JvmName("resourceAppearanceName")
val <M : MissingPolicy> Expr<out ResourceAppearance, M>.name: Expr<String, M> get() = readField("name")

/** Exactly what a resource is called, for where that is edited or compared. Show its [name] to people. */
@get:JvmName("resourceAppearanceLabel")
val <M : MissingPolicy> Expr<out ResourceAppearance, M>.label: Expr<String, M> get() = readField("label")

@get:JvmName("resourceAppearanceAccent")
val <M : MissingPolicy> Expr<out ResourceAppearance, M>.accent: Expr<Color, M> get() = readField("accent")

@get:JvmName("resourceAppearanceIcon")
val <M : MissingPolicy> Expr<out ResourceAppearance, M>.icon: Expr<Icon, M> get() = readField("icon")

/** What a resource is called by its type, such as the event that an entry about events is for. */
@get:JvmName("resourceAppearanceKind")
val <M : MissingPolicy> Expr<out ResourceAppearance, M>.kind: Expr<String, M> get() = readField("kind")

@Suppress("UNCHECKED_CAST")
private fun <V, M : MissingPolicy> Expr<*, M>.readField(key: String): Expr<V, M> = field<V>(key) as Expr<V, M>

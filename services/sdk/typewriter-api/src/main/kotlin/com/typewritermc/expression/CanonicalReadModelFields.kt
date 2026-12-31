package com.typewritermc.expression

import com.typewritermc.types.Color
import com.typewritermc.types.Icon
import skirout.editor.v1.catalog.PublishedType
import skirout.editor.v1.catalog.ResourceAppearance
import skirout.editor.v1.catalog.TypeDisplay
import skirout.editor.v1.catalog.XRayHappened
import skirout.editor.v1.catalog.XRayNow
import skirout.editor.v1.catalog.XRaySight
import skirout.editor.v1.catalog.XRayStory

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

/** What a resource is to the player of an X-ray now. */
@get:JvmName("xrayStoryNow")
val <M : MissingPolicy> Expr<out XRayStory, M>.now: Expr<XRayNow, M> get() = readField("now")

/** The last thing that a resource did for the player of an X-ray. */
@get:JvmName("xrayStoryHappened")
val <M : MissingPolicy> Expr<out XRayStory, M>.happened: Expr<XRayHappened, M> get() = readField("happened")

/** What the resource of an X-ray is called, as people read it. */
@get:JvmName("xrayStoryName")
val <M : MissingPolicy> Expr<out XRayStory, M>.name: Expr<String, M> get() = readField("name")

/** Older histories that came by, in words. */
@get:JvmName("xrayStoryOthers")
val <M : MissingPolicy> Expr<out XRayStory, M>.others: Expr<List<String>, M> get() = readField("others")

@get:JvmName("xrayNowKnown")
val <M : MissingPolicy> Expr<out XRayNow, M>.known: Expr<Boolean, M> get() = readField("known")

@get:JvmName("xrayNowHolds")
val <M : MissingPolicy> Expr<out XRayNow, M>.holds: Expr<Boolean, M> get() = readField("holds")

@get:JvmName("xrayNowWhen")
val <M : MissingPolicy> Expr<out XRayNow, M>.`when`: Expr<String, M> get() = readField("when")

@get:JvmName("xrayNowWords")
val <M : MissingPolicy> Expr<out XRayNow, M>.words: Expr<String, M> get() = readField("words")

@get:JvmName("xrayHappenedKnown")
val <M : MissingPolicy> Expr<out XRayHappened, M>.known: Expr<Boolean, M> get() = readField("known")

@get:JvmName("xrayHappenedFailed")
val <M : MissingPolicy> Expr<out XRayHappened, M>.failed: Expr<Boolean, M> get() = readField("failed")

@get:JvmName("xrayHappenedWhen")
val <M : MissingPolicy> Expr<out XRayHappened, M>.`when`: Expr<String, M> get() = readField("when")

@get:JvmName("xrayHappenedWords")
val <M : MissingPolicy> Expr<out XRayHappened, M>.words: Expr<String, M> get() = readField("words")

@get:JvmName("xrayHappenedCauses")
val <M : MissingPolicy> Expr<out XRayHappened, M>.causes: Expr<List<String>, M> get() = readField("causes")

@Suppress("UNCHECKED_CAST")
private fun <V, M : MissingPolicy> Expr<*, M>.readField(key: String): Expr<V, M> = field<V>(key) as Expr<V, M>

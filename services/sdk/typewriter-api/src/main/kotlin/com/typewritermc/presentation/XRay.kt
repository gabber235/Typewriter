@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.discovery.AuthoringType
import com.typewritermc.discovery.ViewBlock
import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.MissingPolicy
import com.typewritermc.expression.event
import com.typewritermc.expression.failed
import com.typewritermc.expression.literal
import com.typewritermc.expression.outcome
import com.typewritermc.expression.player
import com.typewritermc.types.Resource
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.catalog.XRaySight
import skirout.editor.v1.type_catalog.ExpressionBindingId

/**
 * What a type means in the X-ray, which shows what it does for one player. A type says it inside [xray]. The panel draws
 * the light and counts the time, and the game only supplies what happens.
 */
object XRay {
    /** What it is to the player while it is so. */
    val now = aboutValue<Resource, String>("xray.now")

    /** What it is to the player while it is not so. */
    val otherwise = aboutValue<Resource, String>("xray.otherwise")

    /** What it did, at a moment. */
    val happened = aboutValue<Resource, String>("xray.happened")

    /** What it did belongs to the history of this name. A history shows its last time only. */
    val history = aboutValue<Resource, String>("xray.history")
}

/** The place where a type says what it means in the X-ray. Only [xray] makes one. */
class XRayScope internal constructor(
    internal val sight: Expr<XRaySight, Handled>,
)

/** What the player is called. */
context(scope: XRayScope)
val player: Expr<String, Handled> get() = scope.sight.player

/** What came to it, such as the name of an event. Empty in [now] and [otherwise]. */
context(scope: XRayScope)
val event: Expr<String, Handled> get() = scope.sight.event

/** Whether it went wrong. False in [now] and [otherwise]. */
context(scope: XRayScope)
val failed: Expr<Boolean, Handled> get() = scope.sight.failed

/** What the game tells that it came to for the player. Empty where it tells nothing. */
context(scope: XRayScope)
val outcome: Expr<String, Handled> get() = scope.sight.outcome

/**
 * Says what this type and every type below it mean in the X-ray. All it says nothing about still comes from the types
 * above it, so a type replaces one piece and keeps the others.
 *
 * ```kotlin
 * object AudienceXRay : Authoring {
 *     val xray =
 *         AudienceEntryDefinition.xray {
 *             now(player + " is inside")
 *             otherwise(player + " is outside")
 *         }
 * }
 * ```
 */
fun <P : Layout> AuthoringType<*, P>.xray(body: context(XRayScope) P.() -> Unit): ViewBlock =
    parts(PresentationRole.XRAY) { build -> body(XRayScope(build.xraySight()), this) }

/** What it is to the player while it is so. */
context(_: XRayScope, layout: Layout)
fun now(words: Expr<String, MissingPolicy>) = layout.aboutValue(XRay.now, words)

/** What it is to the player while it is not so. */
context(_: XRayScope, layout: Layout)
fun otherwise(words: Expr<String, MissingPolicy>) = layout.aboutValue(XRay.otherwise, words)

/** What it did. */
context(_: XRayScope, layout: Layout)
fun happened(words: Expr<String, MissingPolicy>) = layout.aboutValue(XRay.happened, words)

context(_: XRayScope, _: Layout)
fun now(words: String) = now(literal(words))

context(_: XRayScope, _: Layout)
fun otherwise(words: String) = otherwise(literal(words))

context(_: XRayScope, _: Layout)
fun happened(words: String) = happened(literal(words))

/**
 * Keeps what it did in one history for each [name]. Every event has its own by default, so entering and leaving are both
 * remembered.
 */
context(_: XRayScope, layout: Layout)
fun history(name: Expr<String, MissingPolicy>) = layout.aboutValue(XRay.history, name)

/** Says nothing there, also where a type above does. */
context(_: XRayScope, layout: Layout)
fun AboutKey<Resource, String>.nothing() = layout.aboutValue(this, null)

/** The bindings through which [xray] reads what the panel fills. */
@GeneratedSdkApi
object PresentedXRay {
    val sight: ExpressionBindingId = ExpressionBindingId(value = "presentation.xray.sight")
    val story: ExpressionBindingId = ExpressionBindingId(value = "presentation.xray.story")
}

@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.discovery.AuthoringType
import com.typewritermc.discovery.ViewBlock
import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.MissingPolicy
import com.typewritermc.expression.kind
import com.typewritermc.expression.literal
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.shortcuts.replace
import com.typewritermc.types.Resource
import skirout.editor.v1.catalog.PresentationRole
import kotlin.reflect.KClass

/**
 * A value that types tell about themselves with [about]. It says nothing about how it looks: every place that shows a
 * resource chooses whether it reads the value and what it makes of it. The nearest type that tells one decides.
 *
 * ```kotlin
 * object AboutQuests { val steps = aboutValue<QuestEntry, Int>("steps") }
 *
 * val about = QuestEntryDefinition.about { AboutQuests.steps(expressions.steps.size) }
 * val card = QuestEntryDefinition.canvasCard { content { AboutQuests.steps { count -> text(count.toText()) } } }
 * ```
 */
class AboutKey<Owner : Resource, Value : Any>
    @PublishedApi
    internal constructor(
        val ownerClass: KClass<Owner>,
        val valueClass: KClass<Value>,
        val name: String,
    )

inline fun <reified Owner : Resource, reified Value : Any> aboutValue(name: String): AboutKey<Owner, Value> {
    require(name.isNotBlank()) { "The name of an about value must not be blank." }
    return AboutKey(Owner::class, Value::class, name)
}

/** What every type can tell about itself. */
object About {
    /** The one line that tells what it does. */
    val summary = aboutValue<Resource, String>("summary")
}

/** The place where a type tells about itself. Only [about] makes one, so nothing can be told anywhere else. */
class AboutScope internal constructor(
    /** What the resource is called by its type. */
    val kind: Expr<String, Handled>,
)

/** Tells about this type and every type below it. All it says nothing about still comes from the types above it. */
fun <P : Layout> AuthoringType<*, P>.about(body: context(AboutScope) P.() -> Unit): ViewBlock =
    parts(PresentationRole.ABOUT) { build -> body(AboutScope(build.resourceAppearance().kind), this) }

/** The one line that tells what a resource does. Where [words] are missing or blank it is the kind. */
context(about: AboutScope, _: Layout)
fun summary(words: Expr<String, MissingPolicy>) = About.summary(words.replace("\n", " ").orIfBlank(about.kind))

context(_: AboutScope, _: Layout)
fun summary(words: String) = summary(literal(words))

/** Has no summary, also where a type above has one. */
context(_: AboutScope, _: Layout)
fun noSummary() = About.summary.none()

/** Tells [value]. Where it is missing, the places that read it show nothing. */
context(_: AboutScope, layout: Layout)
operator fun <Value : Any> AboutKey<*, Value>.invoke(value: Expr<Value, MissingPolicy>) = layout.aboutValue(this, value)

/** Tells nothing, also where a type above does. */
context(_: AboutScope, layout: Layout)
fun AboutKey<*, *>.none() = layout.aboutValue(this, null)

/** Shows [body] with this value of the presented resource, and nothing when it has none. */
context(layout: Layout)
operator fun <Value : Any> AboutKey<*, Value>.invoke(body: Layout.(Expr<Value, Handled>) -> Unit) = layout.withAbout(this, body)

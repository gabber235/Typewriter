@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.discovery.ANY_RESOURCE
import com.typewritermc.elements.ElementDefinition
import com.typewritermc.expression.literal
import com.typewritermc.expression.shortcuts.plus
import com.typewritermc.testkit.elementsOf
import com.typewritermc.testkit.textSubject
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.PresentationPartValue

val XRayTest by testSuite {
    fun built(body: context(XRayScope) Layout.() -> Unit) =
        ElementDefinition
            .xray { body(this) }
            .bind(DefaultPresentationRuntime(), "block")
            .build(PresentationBuildBinding(textSubject().presentationTemplate(), PresentationRole.XRAY))
            .layout

    fun said(body: context(XRayScope) Layout.() -> Unit) = built(body).elementsOf<PresentationElement.PartValueWrapper>().map { it.value }

    test("a type says only what differs, each as a value of its own") {
        val values =
            said {
                now(player + " is inside")
                happened("Came by")
            }

        values.map { it.key.owner }.toSet() shouldBe setOf(ANY_RESOURCE)
        values.map { it.key.name } shouldContainExactly listOf("xray.now", "xray.happened")
        values.forEach { it.value.shouldBeInstanceOf<PresentationPartValue.ExpressionWrapper>() }
    }

    test("a type can say nothing where a type above it says something") {
        said { XRay.happened.nothing() }.single().value shouldBe PresentationPartValue.NONE
    }

    test("a type says what is on one part of the card, and nothing about the others") {
        val parts =
            built { XRayCard.others { xrayWords(literal("Nobody else")) } }
                .elementsOf<PresentationElement.PartWrapper>()
                .map { it.value }

        parts.map { it.key.name } shouldContainExactly listOf("xray.card.others")
    }

    test("every card asks for its parts, and has what each of them says") {
        val parts = built { everyXRayCard() }.elementsOf<PresentationElement.PartWrapper>().map { it.value }
        val asked = parts.filter { it.body == null }.map { it.key.name }
        val given = parts.filter { it.body != null }.map { it.key.name }

        asked.toSet() shouldBe given.toSet() - "xray.card"
    }

    test("a layout beside what it says is refused, since the X-ray would not show it") {
        shouldThrow<IllegalArgumentException> { said { divider() } }
    }
}

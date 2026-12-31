@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.discovery.ANY_RESOURCE
import com.typewritermc.discovery.ViewBlock
import com.typewritermc.elements.ElementDefinition
import com.typewritermc.elements.canvasCard
import com.typewritermc.expression.literal
import com.typewritermc.testkit.buildPresentation
import com.typewritermc.testkit.elementsOf
import com.typewritermc.testkit.textSubject
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeSingleton
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.PresentationPartId
import skirout.editor.v1.presentation.PresentationPartValue

val AboutTest by testSuite {
    val summaryId = PresentationPartId(owner = ANY_RESOURCE, name = "summary")

    test("a type tells its summary as a value, which says nothing about how it looks") {
        val told = ElementDefinition.about { summary("Shows the way") }.built(PresentationRole.ABOUT)

        told.layout.elementsOf<PresentationElement.PartValueWrapper>().shouldBeSingleton {
            it.value.key shouldBe summaryId
            it.value.value.shouldBeInstanceOf<PresentationPartValue.ExpressionWrapper>()
        }
    }

    test("a type can have no summary, also where a type above it has one") {
        val told = ElementDefinition.about { noSummary() }.built(PresentationRole.ABOUT)

        told.layout
            .elementsOf<PresentationElement.PartValueWrapper>()
            .single()
            .value.value shouldBe PresentationPartValue.NONE
    }

    test("any place reads a summary as text to show in its own way") {
        val read =
            buildPresentation { About.summary { words -> text(words) } }
                .layout
                .elementsOf<PresentationElement.PartReadWrapper>()
                .single()
                .value

        read.key shouldBe summaryId
        read.binding.type shouldBe TEXT_SLOT
        read.child.elementsOf<PresentationElement.TextWrapper>().size shouldBe 1
    }

    test("a resource is called what the layout says, above the summary its type tells") {
        val ground =
            buildPresentation {
                resourceGround {
                    resourceMark()
                    resourceLabel(literal("The quay"))
                    resourceLabel(literal("The quay"), detail = null)
                }
            }.layout
                .elementsOf<PresentationElement.ResourceGroundWrapper>()
                .single()
                .value

        ground.child.elementsOf<PresentationElement.ResourceMarkWrapper>().size shouldBe 1
        ground.child.elementsOf<PresentationElement.ResourceLabelWrapper>().map { it.value.detail } shouldBe
            listOf(summaryId, null)
    }

    test("a layout beside the parts of a card is refused, since no card would show it") {
        shouldThrow<IllegalArgumentException> {
            ElementDefinition.canvasCard { text(literal("Nowhere")) }.built(PresentationRole.ITEM)
        }.message shouldBe "This only says what parts are, so a layout of its own would never show. Put it inside a part."
    }
}

private fun ViewBlock.built(role: PresentationRole): PresentationBuildResult =
    bind(DefaultPresentationRuntime(), "block").build(PresentationBuildBinding(textSubject().presentationTemplate(), role))

@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.presentation.PresentationEdgeLength.Share
import com.typewritermc.testkit.buildPresentation
import com.typewritermc.testkit.elementsOf
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.presentation.PresentationContainerShape
import skirout.editor.v1.presentation.PresentationEdgeRun
import skirout.editor.v1.presentation.PresentationEdgeShare
import skirout.editor.v1.presentation.PresentationEdgeStep
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.PresentationEdgeLength as WireLength

val PresentationShapeTest by testSuite {
    test("an edge goes on at the depth the step before it came to") {
        val tab =
            edge {
                straight(Share(0.4, atMost = 96.0))
                curve(depth = 7.0, length = 16.0)
                straight()
            }

        tab.steps shouldBe
            listOf(
                run(WireLength.ShareWrapper(PresentationEdgeShare(of = 0.4, atMost = 96.0)), depth = 0.0),
                run(WireLength.PixelsWrapper(16.0), depth = 7.0, smooth = true),
                run(WireLength.RestWrapper(1.0), depth = 7.0),
            )
    }

    test("a repeated piece that ends at another depth is refused, since the next one would not meet it") {
        shouldThrow<IllegalArgumentException> { edge { repeat(every = 20.0) { slant(depth = 5.0) } } }
            .message shouldBe "A repeated piece must end at the depth it began at, 0.0, but ends at 5.0."
    }

    test("lengths and depths that cannot be drawn are refused") {
        listOf<PresentationEdgeScope.() -> Unit>(
            { straight(0.0) },
            { straight(Share(1.5)) },
            { slant(depth = -1.0) },
            { bite(radius = Double.NaN) },
            { repeat(every = 0.0) { straight() } },
            {},
        ).forEach { wrong -> shouldThrow<IllegalArgumentException> { edge(wrong) } }
    }

    test("a container takes a shape of its own") {
        val shape = PresentationShape(top = edge { bite(radius = 7.0) })
        val container =
            buildPresentation { container(ContainerStyle(shape = shape)) {} }
                .layout
                .elementsOf<PresentationElement.ContainerWrapper>()
                .single()

        val own = container.value.shape.shouldBeInstanceOf<PresentationContainerShape.OwnWrapper>()
        own.value.top
            ?.steps
            ?.size shouldBe 1
        own.value.bottom shouldBe null
    }
}

private fun run(
    length: WireLength,
    depth: Double,
    smooth: Boolean = false,
) = PresentationEdgeStep.RunWrapper(PresentationEdgeRun(length = length, depth = depth, smooth = smooth))

@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.capability.RealmComputationCapabilityRef
import com.typewritermc.expression.Expr
import com.typewritermc.expression.MissingPolicy
import com.typewritermc.expression.field
import com.typewritermc.expression.input
import com.typewritermc.testkit.elementsOf
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.type_catalog.CapabilityId

private val SHOUT = RealmComputationCapabilityRef(CapabilityId(value = "shout"), String::class, StyledText::class)

/** A text the realm computes, as a presentation declares it. */
val ComputedTextTest by testSuite {
    fun build(payload: Expr<String, MissingPolicy>) = build(emptyList()) { it.computedText(SHOUT, payload) }

    test("a computed text names its computation and what it computes from") {
        val result = build(input<String>(CONFIGURED_VALUE).field<String>("title"))

        val shown =
            result.layout
                .elementsOf<PresentationElement.ComputedTextWrapper>()
                .single()
                .value
        shown.capability shouldBe SHOUT.id
        result.dependencies.capabilities shouldContain SHOUT.id
    }

    test("a computed text from a field that does not exist fails the build") {
        shouldThrow<IllegalArgumentException> { build(input<String>(CONFIGURED_VALUE).field<String>("nothing")) }
    }
}

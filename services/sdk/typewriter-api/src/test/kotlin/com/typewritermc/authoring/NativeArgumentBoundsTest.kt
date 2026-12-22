@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.authoring

import com.typewritermc.types.NativeBindingException
import com.typewritermc.types.NativeBindingResolver
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind

val NativeArgumentBoundsTest by testSuite {
    test("native binding refuses an opaque portable argument the compiled Kotlin bound does not allow") {
        val arguments =
            AppliedNativeArguments(
                listOf(ScalarKind.TEXT.use),
                listOf(OpaqueBinding),
                NativeBindingResolver { error("No binding is resolved.") },
            )

        shouldThrow<NativeBindingException> { arguments.requireOpaqueCompatibility(emptySet()) }.code shouldBe
            "opaque_native_argument_violates_bound"
    }
}

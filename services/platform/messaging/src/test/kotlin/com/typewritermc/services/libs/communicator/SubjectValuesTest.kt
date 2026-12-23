package com.typewritermc.services.libs.communicator

import com.typewritermc.services.libs.communicator.address.decodeSubjectToken
import com.typewritermc.services.libs.communicator.address.encodeSubjectToken
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe

val SubjectValuesTest by testSuite {
    test("a free subject value round trips without widening the subscription") {
        shouldThrow<IllegalArgumentException> { encodeSubjectToken("") }
        encodeSubjectToken("local.realm") shouldBe "vbG9jYWwucmVhbG0"
        for (value in listOf("local.realm", "a b.*>{}", "☃")) {
            val token = encodeSubjectToken(value)
            token.any { it in ".*>{}" || it.isWhitespace() } shouldBe false
            decodeSubjectToken(token) shouldBe value
        }
    }

    test("a token that encodes no value is invalid") {
        malformedSubjectTokens.forEach { token ->
            withClue(token) { shouldThrow<IllegalArgumentException> { decodeSubjectToken(token) } }
        }
    }
}

/** Tokens that miss the prefix, the value, the alphabet, valid UTF-8 or the one canonical spelling. */
internal val malformedSubjectTokens = listOf("garbage", "v", "v!", "v_w", "vYQ==", "vYR")

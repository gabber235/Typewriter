package com.typewritermc.services.libs.communicator

import com.typewritermc.services.libs.communicator.address.encodeSubjectToken
import com.typewritermc.services.libs.communicator.address.decodeSubjectToken
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.assertions.throwables.shouldThrow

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
}

package com.typewritermc.services.libs.communicator

import com.typewritermc.services.libs.communicator.address.AddressValues
import com.typewritermc.services.libs.communicator.address.MessageAddress
import com.typewritermc.services.libs.communicator.address.addressTemplate
import com.typewritermc.services.libs.communicator.address.addressValuesOf
import com.typewritermc.services.libs.communicator.address.decodeSubjectToken
import com.typewritermc.services.libs.communicator.address.encodeSubjectToken
import com.typewritermc.services.libs.communicator.contract.OperationOutcome
import com.typewritermc.services.libs.communicator.contract.ResponseClassification
import com.typewritermc.services.libs.communicator.contract.ResponseOutcome
import com.typewritermc.services.libs.communicator.contract.ResponseVariant
import com.typewritermc.services.libs.communicator.contract.operationOutcome
import com.typewritermc.services.libs.communicator.testing.ExampleAddress
import com.typewritermc.services.libs.communicator.transport.InboundMessage
import com.typewritermc.services.libs.communicator.transport.MessageHeaders
import com.typewritermc.services.libs.communicator.transport.OutboundMessage
import com.typewritermc.services.libs.communicator.transport.Payload
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import java.util.Locale

val CoreFoundationsTest by testSuite {
    val template =
        "realm.{service}.organization.{organization}".addressTemplate(
            { addressValuesOf("service" to it.service, "organization" to it.organization) },
            { ExampleAddress(it.require("service"), it.require("organization")) },
        )

    test("response classifications map to every typed operation outcome") {
        ResponseClassification(ResponseOutcome.SUCCESS, ResponseVariant.of("success"))
            .operationOutcome("value") shouldBe OperationOutcome.Success("value")
        ResponseClassification(ResponseOutcome.DOMAIN_ERROR, ResponseVariant.of("domain-error"))
            .operationOutcome("value") shouldBe OperationOutcome.DomainError("value")
        ResponseClassification(ResponseOutcome.INTERNAL_ERROR, ResponseVariant.of("internal-error"))
            .operationOutcome("value") shouldBe OperationOutcome.InternalError("value")
    }

    test("payload copies source and returned bytes") {
        val source = byteArrayOf(1, 2, 3)
        val payload = Payload.copyOf(source)
        val initialHash = payload.hashCode()
        val returned = payload.toByteArray()

        source[0] = 9
        returned[1] = 8

        payload.toByteArray() shouldBe byteArrayOf(1, 2, 3)
        payload.hashCode() shouldBe initialHash
    }

    test("payload equality and hashing use content") {
        val first = Payload.copyOf(byteArrayOf(1, 2, 3))
        val second = Payload.copyOf(byteArrayOf(1, 2, 3))

        first shouldBe second
        first.hashCode() shouldBe second.hashCode()
        mapOf(first to "value")[second] shouldBe "value"
    }

    test("addresses render and structurally match") {
        val value = ExampleAddress("engine", "org-1")
        template.render(value).value shouldBe "realm.engine.organization.org-1"
        template.match(MessageAddress.of("realm.engine.organization.org-1")) shouldBe value
        template.match(MessageAddress.of("other.engine.organization.org-1")) shouldBe null
    }

    test("an address whose free value cannot be decoded matches nothing") {
        val free =
            "search.{search}".addressTemplate<String>(
                { addressValuesOf("search" to encodeSubjectToken(it)) },
                { decodeSubjectToken(it.require("search")) },
            )

        free.match(free.render("local.realm")) shouldBe "local.realm"
        malformedSubjectTokens.forEach { token ->
            withClue(token) { free.match(MessageAddress.of("search.$token")) shouldBe null }
        }
    }

    test("a parser that asks for a value its template lacks fails instead of matching nothing") {
        val broken = "search.{search}".addressTemplate<String>({ addressValuesOf("search" to it) }, { it.require("missing") })

        shouldThrow<IllegalArgumentException> { broken.match(MessageAddress.of("search.any")) }
    }

    test("a bound subscription listens on its one address and still reads it") {
        val value = ExampleAddress("engine", "org-1")
        val bound = template.subscribedAt(value)

        template.subscriptionPattern.value shouldBe "realm.*.organization.*"
        bound.subscriptionPattern.value shouldBe "realm.engine.organization.org-1"
        bound.match(bound.render(value)) shouldBe value
    }

    test("a partly bound subscription listens on every value of its open placeholders and still reads them") {
        val bound = template.subscribedWhere("organization" to "org-1")

        bound.subscriptionPattern.value shouldBe "realm.*.organization.org-1"
        bound.match(MessageAddress.of("realm.engine.organization.org-1")) shouldBe ExampleAddress("engine", "org-1")
        shouldThrow<IllegalArgumentException> { template.subscribedWhere("member" to "org-1") }
        shouldThrow<IllegalArgumentException> { template.subscribedWhere("organization" to "*") }
    }

    test("patterns reject malformed literals and placeholders") {
        listOf(
            "",
            " ",
            ".a",
            "a.",
            "a..b",
            "a.*",
            "a.>",
            "a. b",
            "a.{x}.{x}",
            "a.{bad-name}",
            "a.{1bad}",
            "a.{}",
            "a.{{x}}",
            "a.{x",
            "a.x}",
            "a.x{y}",
        ).forEach { pattern ->
            shouldThrow<IllegalArgumentException> {
                pattern.addressTemplate({ addressValuesOf() }, { Any() })
            }
        }
    }

    test("concrete addresses and rendered values reject injection") {
        listOf("", " ", ".a", "a.", "a..b", "a.*", "a.>", "a.{x}", "a.x y").forEach {
            shouldThrow<IllegalArgumentException> { MessageAddress.of(it) }
        }
        listOf("", "bad.value", "*", ">", "{bad}", "bad value", "bad\tvalue").forEach { value ->
            shouldThrow<IllegalArgumentException> { template.render(ExampleAddress(value, "org")) }
        }
    }

    test("renderer keys and address values are exact and unique") {
        shouldThrow<IllegalArgumentException> { AddressValues.of("key" to "one", "key" to "two") }
        val missing = "a.{x}".addressTemplate({ addressValuesOf() }, { ExampleAddress("", "") })
        val extra = "a.{x}".addressTemplate({ addressValuesOf("x" to "x", "y" to "y") }, { ExampleAddress("", "") })
        shouldThrow<IllegalArgumentException> { missing.render(ExampleAddress("x", "y")) }
        shouldThrow<IllegalArgumentException> { extra.render(ExampleAddress("x", "y")) }
    }

    test("headers compare without case or insertion order and preserve value order") {
        val first = MessageHeaders.of("TraceParent" to "one", "X-Test" to "a", "traceparent" to "two")
        val second = MessageHeaders.of("x-test" to "a", "TRACEPARENT" to "one", "TraceParent" to "two")
        first shouldBe second
        first.hashCode() shouldBe second.hashCode()
        first shouldBe first
        (first == MessageHeaders.of("traceparent" to "two", "traceparent" to "one", "x-test" to "a")) shouldBe false
    }

    test("header canonicalization is independent of default locale") {
        val previous = Locale.getDefault()
        try {
            Locale.setDefault(Locale.forLanguageTag("tr-TR"))
            MessageHeaders.of("I-Test" to "value")["i-test"] shouldBe listOf("value")
        } finally {
            Locale.setDefault(previous)
        }
    }

    test("header lookup and iteration cannot mutate source") {
        val headers = MessageHeaders.of("X-Test" to "one")
        shouldThrow<UnsupportedOperationException> { (headers["x-test"] as MutableList<String>).add("two") }
        val iterated = headers.first().second
        shouldThrow<UnsupportedOperationException> { (iterated as MutableList<String>).clear() }
        headers["x-test"] shouldBe listOf("one")
    }

    test("headers reject invalid names and unsafe values") {
        listOf("", "x test", "x:test", "x(test)", "x@test", "x\tname", "x\u0080name").forEach {
            shouldThrow<IllegalArgumentException> { MessageHeaders.of(it to "value") }
        }
        listOf("nul\u0000", "cr\r", "lf\n", "bell\u0007", "delete\u007f").forEach {
            shouldThrow<IllegalArgumentException> { MessageHeaders.of("X-Test" to it) }
        }
        MessageHeaders.of("X-Test" to "tab\tallowed")["x-test"] shouldBe listOf("tab\tallowed")
    }

    test("header diagnostics expose only the header count") {
        MessageHeaders.of("Authorization" to "secret", "X-Test" to "value").toString() shouldBe "MessageHeaders(size=2)"
    }

    test("inbound and outbound envelopes use content equality and complete hashes") {
        val headers = MessageHeaders.of("X-Test" to "one")
        val address = MessageAddress.of("book.get")
        val reply = MessageAddress.of("reply.here")
        val outbound = OutboundMessage(address, byteArrayOf(1, 2), reply, headers)
        outbound shouldBe OutboundMessage(address, byteArrayOf(1, 2), reply, MessageHeaders.of("x-test" to "one"))
        outbound.hashCode() shouldBe OutboundMessage(address, byteArrayOf(1, 2), reply, headers).hashCode()
        val inbound = InboundMessage(address, byteArrayOf(1, 2), reply, headers)
        inbound shouldBe InboundMessage(address, byteArrayOf(1, 2), reply, MessageHeaders.of("x-test" to "one"))
        inbound.hashCode() shouldBe InboundMessage(address, byteArrayOf(1, 2), reply, headers).hashCode()
    }
}

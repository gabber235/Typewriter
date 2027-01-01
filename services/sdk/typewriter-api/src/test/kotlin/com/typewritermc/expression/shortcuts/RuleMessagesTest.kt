package com.typewritermc.expression.shortcuts

import com.typewritermc.configuration.ConfigurationCollectionScope
import com.typewritermc.configuration.DefaultConfigurationCollectionScope
import com.typewritermc.testkit.durationField
import com.typewritermc.testkit.integerField
import com.typewritermc.testkit.listField
import com.typewritermc.testkit.nullableTextField
import com.typewritermc.testkit.textField
import com.typewritermc.testkit.timestampField
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

/** What a creator reads about a value that breaks the one rule [configure] declares. */
private fun told(configure: (ConfigurationCollectionScope) -> Unit): String =
    DefaultConfigurationCollectionScope(OWNER)
        .also(configure)
        .collected()
        .recipes
        .single()
        .rules
        .single()
        .diagnostic.message

/** The panel puts the name of the field before these, such as "Name: Must not be empty", so none of them says "value". */
val RuleMessagesTest by testSuite {
    test("a limit is told with its number") {
        told { integerField(it).minimum(5) } shouldBe "Must be at least 5"
        told { integerField(it).minimum(5, inclusive = false) } shouldBe "Must be more than 5"
        told { integerField(it).maximum(5) } shouldBe "Must be at most 5"
        told { integerField(it).maximum(5, inclusive = false) } shouldBe "Must be less than 5"
        told { integerField(it).between(1, 255) } shouldBe "Must be from 1 to 255"
        told { integerField(it).multipleOf(5) } shouldBe "Must be a multiple of 5"
        told { durationField(it).minimum(90.seconds) } shouldBe "Must be at least 1m 30s"
        told { timestampField(it).notBefore(Instant.parse("2027-01-01T00:00:00Z")) } shouldBe "Must not be before 2027-01-01T00:00:00Z"
    }

    test("a size is told with what it counts, one of it apart from several") {
        told { textField(it).minimumLength(1) } shouldBe "Must be at least 1 character long"
        told { textField(it).maximumLength(16) } shouldBe "Must be at most 16 characters long"
        told { textField(it).lengthBetween(2, 4) } shouldBe "Must be 2 to 4 characters long"
        told { textField(it).maximumLines(2) } shouldBe "Must be at most 2 lines long"
        told { listField(it).minimumItems(1) } shouldBe "Must have at least 1 item"
        told { listField(it).maximumItems(3) } shouldBe "Must have at most 3 items"
        told { listField(it).itemsBetween(2, 4) } shouldBe "Must have 2 to 4 items"
    }

    test("what a text has to look like is told with an example of it") {
        told { textField(it).nonEmpty() } shouldBe "Must not be empty"
        told { textField(it).startsWith("re") } shouldBe "Must start with \"re\""
        told { textField(it).endsWith(".json") } shouldBe "Must end with \".json\""
        told { textField(it).oneOf(listOf("day", "night")) } shouldBe "Must be one of these: day, night"
        told { nullableTextField(it).notNull() } shouldBe "Must be filled in"
    }
}

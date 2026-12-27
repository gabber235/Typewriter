package com.typewritermc.engine.paper.text

import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.formulas
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import java.nio.file.Path

private val minecraft =
    GeneratedProviderArtifact(
        ArtifactId("typewritermc:minecraft"),
        Path.of(
            RichText::class.java.protectionDomain.codeSource.location
                .toURI(),
        ),
    )

private val textCatalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore, minecraft))

/** Each template a creator can write for a rich text, with the MiniMessage it gives. */
private val TEMPLATES =
    listOf(
        "<gold>Ferry</gold>" to "<gold>Ferry</gold>",
        "<gold>${'$'}{\"<red>Ann\"}" to "<gold>\\\\<red>Ann",
        "a${'$'}{\"<red>b\".format()}c" to "a<embed:'<red>b'>c",
        "<color:${'$'}{\"red\"}>${'$'}{1 + 2}" to "<color:'red'>3",
    )

// What the capability's functions do is proven beside them. These run as formulas on a Realm that loads the capability,
// so its generated types and functions are the ones the checker picks a template from.
val RichTextFormulaTest by testSuite {
    test("a string template where rich text is expected becomes MiniMessage with its values as data") {
        val page =
            setup("rich-text-formulas") {
                formulaPage {
                    TEMPLATES.forEachIndexed { index, (template, written) ->
                        formula("text$index", booleanUse, "let text: RichText = \"$template\"\ntext == \"$written\".format()")
                    }
                }
            }

        withSetup(page, catalog = textCatalog) { demo ->
            TEMPLATES.forEachIndexed { index, (template, _) ->
                withClue(template) {
                    errorCodesOn(demo.named("text$index")).shouldBeEmpty()
                    formulas.value(demo.named("text$index")) shouldBe true
                }
            }
        }
    }

    test("a value that cannot stand in its tag fails the formula with what the tag takes") {
        val page =
            setup("rich-text-refusals") {
                formulaPage {
                    formula("loud", booleanUse, "let text: RichText = \"<color:${'$'}{\"loud\"}>a\"\ntext == \"a\".format()")
                }
            }

        withSetup(page, catalog = textCatalog) { demo ->
            errorCodesOn(demo.named("loud")) shouldBe listOf("formula_failed")
            shouldThrow<AssertionError> { formulas.value(demo.named("loud")) }.message shouldContain "`loud` is not a colour"
        }
    }
}

package com.typewritermc.engine.paper

import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.engine.minecraft.key.PotionEffectTypeDefinition
import com.typewritermc.engine.minecraft.player.PotionEffect
import com.typewritermc.engine.minecraft.player.PotionEffectDefinition
import com.typewritermc.formula.NamedValue
import com.typewritermc.formula.RecordValue
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.formulas
import com.typewritermc.realm.testing.serve
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import java.nio.file.Path
import kotlin.time.Duration

private val minecraft =
    GeneratedProviderArtifact(
        ArtifactId("typewritermc:minecraft"),
        Path.of(
            PotionEffect::class.java.protectionDomain.codeSource.location
                .toURI(),
        ),
    )

private val potionCatalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore, minecraft))

/** What a creator learns about an effect no player can have, on a Realm with the capability's own types and rules. */
val PotionEffectFormulaTest by testSuite {
    val speed = PotionEffectType.of("speed")
    val type = PotionEffectDefinition.id.use()

    test("an effect written with an impossible level or duration is an error before it is published") {
        val page =
            setup("written-potions") {
                formulaPage {
                    definition("endless", type, PotionEffect(speed, duration = null, level = 256))
                    definition("weakest", type, PotionEffect(speed, level = 0))
                    definition("over", type, PotionEffect(speed, duration = Duration.ZERO))
                }
            }
        withSetup(page, catalog = potionCatalog) { demo ->
            serve(emptyList(), emptyMap())
            errorCodesOn(demo.named("endless")).shouldBeEmpty()
            errorsOn(demo.named("weakest")).map { it.message } shouldContainExactly listOf("Value is outside the allowed range")
            errorsOn(demo.named("over")).map { it.message } shouldContainExactly listOf("Value is below its minimum")
        }
    }

    test("a formula can give an impossible level, which stays a value the action can refuse") {
        val page =
            setup("computed-potions") {
                formulaPage {
                    formula(
                        "computed",
                        type,
                        "PotionEffect(minecraft.potionEffect.speed, duration = null, level = 200 + 100, " +
                            "ambient = false, particles = true, icon = true)",
                    )
                }
            }
        withSetup(page, catalog = potionCatalog) { demo ->
            serve(emptyList(), emptyMap())
            errorCodesOn(demo.named("computed")).shouldBeEmpty()
            formulas.value(demo.named("computed")) shouldBe
                RecordValue(
                    type,
                    mapOf(
                        "type" to NamedValue(PotionEffectTypeDefinition.id.use(), speed.key),
                        "duration" to null,
                        "level" to 300,
                        "ambient" to false,
                        "particles" to true,
                        "icon" to true,
                    ),
                )
        }
    }
}

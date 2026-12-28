package com.typewritermc.engine.paper.item

import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.engine.minecraft.item.FoundItemDefinition
import com.typewritermc.engine.minecraft.item.InventoryDefinition
import com.typewritermc.engine.minecraft.item.ItemDefinition
import com.typewritermc.engine.minecraft.space.LocationDefinition
import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.engine.minecraft.space.WorldDefinition
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.types.functionUse
import com.typewritermc.types.integerScalar
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.IntegerWidth
import java.nio.file.Path

private val minecraft =
    GeneratedProviderArtifact(
        ArtifactId("typewritermc:minecraft"),
        Path.of(
            World::class.java.protectionDomain.codeSource.location
                .toURI(),
        ),
    )

val InventoryFormulaTest by testSuite {
    test("a creator can recognise an item by its tag and count such items in an inventory") {
        val matches = functionUse(parameters = listOf("item" to FoundItemDefinition.id.use()), result = booleanUse)
        val counts =
            functionUse(
                parameters = listOf("inventory" to InventoryDefinition.id.use()),
                result = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use,
            )
        val page =
            setup("inventory-formulas") {
                formulaPage {
                    formula("genuine", matches, "item.stack.customData?.text(\"ticket\") == \"ferry\"")
                    formula("tickets", counts, "inventory.count { it.stack.customData?.text(\"ticket\") == \"ferry\" }")
                    formula("unanswered", matches, "item.stack.customData?.text(\"ticket\")")
                }
            }

        withSetup(page, catalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore, minecraft))) { demo ->
            errorCodesOn(demo.named("genuine")).shouldBeEmpty()
            errorCodesOn(demo.named("tickets")).shouldBeEmpty()
            errorCodesOn(demo.named("unanswered")).shouldNotBeEmpty()
        }
    }

    test("a world can be a key of a variable, and an item or a location cannot") {
        val page =
            setup("minecraft-keys") {
                formulaPage {
                    variable("visits", kept = keyed("world" to WorldDefinition.id.use()))
                    variable("sales", kept = keyed("item" to ItemDefinition.id.use()))
                    variable("claims", kept = keyed("corner" to LocationDefinition.id.use()))
                }
            }
        withSetup(page, catalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore, minecraft))) { demo ->
            errorCodesOn(demo.named("visits")).shouldBeEmpty()
            for (name in listOf("sales", "claims")) errorCodesOn(demo.named(name)) shouldBe listOf("key_type")
        }
    }
}

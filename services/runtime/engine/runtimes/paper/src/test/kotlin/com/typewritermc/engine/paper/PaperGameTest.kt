package com.typewritermc.engine.paper

import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.ItemDefaults
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.key.ItemTypeDefinition
import com.typewritermc.engine.minecraft.server.GameReport
import com.typewritermc.engine.minecraft.server.GameReportDefinition
import com.typewritermc.engine.minecraft.server.ItemReportDefinition
import com.typewritermc.engine.minecraft.server.reportedBy
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.loader.api.GameServer
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.serve
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.warningsOn
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.types.functionUse
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import java.nio.file.Path

/** One server with the release and the item types it reported. */
private class Paper(
    val name: String,
    val version: GameVersion,
    vararg val items: String,
) {
    val engine = Engine(EngineId(name))
}

private suspend fun RealmFixture.serve(vararg servers: Paper) =
    serve(
        servers.map { GameServer(it.name, connected = true) },
        mapOf(
            GameReportDefinition.id to servers.map { GameReport(it.engine, it.version) },
            ItemReportDefinition.id to
                servers.map { paper -> paper.items.associate { ItemType.of(it) to ItemDefaults() }.reportedBy(paper.engine) },
        ),
    )

/** What a server says of its Minecraft, and what a creator does with it, over the types and functions of the capability. */
val PaperGameTest by testSuite {
    test("a release is read by its numbers, and a snapshot has none") {
        releaseOf("1.21.4") shouldBe GameVersion(1, 21, 4)
        releaseOf("26.3") shouldBe GameVersion(26, 3)
        releaseOf("25w14craftmine") shouldBe null
        releaseOf("1.21.5-rc1") shouldBe null
    }

    test("a book on two releases gives each server an item it has, and only a server without its item is wrong") {
        val gives =
            functionUse(context = listOf("protagonist" to ProtagonistDefinition.id.use()), result = ItemTypeDefinition.id.use())
        val source =
            "if (engine.gameVersion >= minecraft.version.`1.21.9`) { minecraft.item.copper_sword } else { minecraft.item.iron_sword }"
        val old = Paper("lobby", GameVersion(1, 21, 4), "iron_sword")
        val new = Paper("dungeons", GameVersion(1, 21, 10), "iron_sword", "copper_sword")
        val page = setup("paper-game") { formulaPage { formula("gift", gives, source) } }
        withSetup(page, catalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore, MINECRAFT))) { demo ->
            serve(old, new)
            settle()
            errorsOn(demo.named("gift")).shouldBeEmpty()
            warningsOn(demo.named("gift")).shouldBeEmpty()

            serve(Paper("lobby", GameVersion(1, 21, 9), "iron_sword"), new)
            settle()
            errorsOn(demo.named("gift")).map { it.message } shouldBe
                listOf("The ${ItemType.label} `minecraft:copper_sword` does not exist on lobby.")
        }
    }
}

private val MINECRAFT =
    GeneratedProviderArtifact(
        ArtifactId("typewritermc:minecraft"),
        Path.of(
            GameVersion::class.java.protectionDomain.codeSource.location
                .toURI(),
        ),
    )

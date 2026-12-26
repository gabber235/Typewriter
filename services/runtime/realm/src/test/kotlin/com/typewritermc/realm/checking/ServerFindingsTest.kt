package com.typewritermc.realm.checking

import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.loader.api.GameServer
import com.typewritermc.realm.authoring.ServerKnowledge
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.OreServer
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.publicationBlockers
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.rerunSince
import com.typewritermc.realm.testing.resources
import com.typewritermc.realm.testing.serve
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.settledRuns
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.statusesOf
import com.typewritermc.realm.testing.warningsOn
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureGame
import com.typewritermc.testing.routes.FixtureGameDefinition
import com.typewritermc.testing.routes.FixtureOre
import com.typewritermc.testing.routes.FixtureOreDefinition
import com.typewritermc.testing.routes.FixtureOreFacts
import com.typewritermc.testing.routes.FixtureOres
import com.typewritermc.testing.routes.FixtureOresDefinition
import com.typewritermc.testing.routes.FixtureVein
import com.typewritermc.testing.routes.FixtureVeinDefinition
import com.typewritermc.types.functionUse
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import skirout.editor.v1.checking.FindingStatus
import skirout.editor.v1.type_catalog.PathSegment

/** What a creator hears when content names something the realm's game servers say something about. */
val ServerFindingsTest by testSuite {
    val ore = FixtureOreDefinition.id.use()
    val vein = FixtureVeinDefinition.id.use()
    val page =
        setup("server-findings") {
            formulaPage {
                definition("coal", ore, FixtureOre("coal"))
                definition("gold", ore, FixtureOre("gold"))
                definition("vein", vein, FixtureVein(FixtureOre("coal"), 40))
            }
        }

    test("a value a server lacks blocks publication and names every server that lacks it") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            serve(OreServer("dungeons", mapOf("coal" to 50)), OreServer("lobby", emptyMap()), OreServer("arena", emptyMap()))
            settle()

            errorsOn(demo.named("coal")).map { it.message } shouldContainExactly listOf("The ore `coal` does not exist on arena, lobby.")
            publicationBlockers()
                .filter { it.primary?.resource == demo.named("coal") }
                .map { it.code } shouldBe listOf("server_lacks_value")
        }
    }

    test("a server that never reported warns without blocking, and says when it is offline") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            serve(OreServer("dungeons", null), OreServer("lobby", null, connected = false))

            warningsOn(demo.named("coal")) shouldContainExactly
                listOf(
                    "Nobody knows yet whether the ore `coal` exists on dungeons: no report came in.",
                    "Nobody knows whether the ore `coal` exists on lobby: offline, and no report ever came in.",
                )
            publicationBlockers().filter { it.primary?.resource == demo.named("coal") }.shouldBeEmpty()
        }
    }

    test("a server that reported without being able to list its ores is unknown, and not one that never reported") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            serve(OreServer("dungeons", emptyMap(), lists = false))
            settle()

            warningsOn(demo.named("coal")) shouldContainExactly
                listOf("Nobody can check whether the ore `coal` exists on dungeons: a report came in, and it cannot tell.")
            errorsOn(demo.named("coal")).shouldBeEmpty()
        }
    }

    test("a server that went offline still answers with its last report") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            serve(OreServer("dungeons", mapOf("coal" to 50), connected = false))
            settle()

            warningsOn(demo.named("coal")).shouldBeEmpty()
            errorsOn(demo.named("coal")).shouldBeEmpty()
            errorsOn(demo.named("gold")).map { it.code } shouldBe listOf("server_lacks_value")
        }
    }

    test("a value that fits one server and not another says on which, at the field that is wrong") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            serve(OreServer("dungeons", mapOf("coal" to 50)), OreServer("lobby", mapOf("coal" to 30)))
            settle()

            val finding = errorsOn(demo.named("vein")).single()
            finding.message shouldBe "On lobby: `coal` lies at most 30 deep."
            finding.primary
                ?.path
                ?.segments
                ?.last() shouldBe PathSegment.createField(name = "depth")
        }
    }

    test("a value that works less well on a server warns there without blocking") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            serve(OreServer("dungeons", mapOf("coal" to 50), release = 1), OreServer("lobby", mapOf("coal" to 40), release = 1))
            settle()

            warningsOn(demo.named("vein")) shouldContainExactly listOf("On lobby: No `coal` lies below this vein.")
            errorsOn(demo.named("vein")).shouldBeEmpty()
            publicationBlockers().filter { it.primary?.resource == demo.named("vein") }.shouldBeEmpty()
        }
    }

    test("a formula is judged by the value it gives, and one that only passes on a value stays quiet about it") {
        val computed =
            setup("server-findings-computed") {
                formulaPage {
                    val gold = definition("gold", ore, FixtureOre("gold"))
                    formula("made", ore, "fixtureOre(\"silver\")")
                    bound("same", ore, "gold", mapOf("gold" to gold))
                }
            }
        withSetup(computed, catalog = routeFixtureCatalog) { demo ->
            serve(OreServer("dungeons", mapOf("coal" to 50)))
            settle()

            errorsOn(demo.named("made")).map { it.message } shouldContainExactly listOf("The ore `silver` does not exist on dungeons.")
            errorsOn(demo.named("gold")).map { it.code } shouldBe listOf("server_lacks_value")
            errorsOn(demo.named("same")).shouldBeEmpty()
        }
    }

    /** What a creator hears of the function [source], which gives an ore on whichever server runs it. */
    suspend fun findingsOf(
        source: String,
        vararg servers: OreServer,
    ): Pair<List<String>, List<String>> {
        val picks =
            functionUse(
                context = listOf("protagonist" to ProtagonistDefinition.id.use()),
                parameters = listOf("deep" to booleanUse),
                result = ore,
            )
        val content = setup("server-findings-written") { formulaPage { formula("pick", picks, source) } }
        lateinit var found: Pair<List<String>, List<String>>
        withSetup(content, catalog = routeFixtureCatalog) { demo ->
            serve(*servers)
            settle()
            found = errorsOn(demo.named("pick")).map { it.message } to warningsOn(demo.named("pick"))
        }
        return found
    }

    val rich = OreServer("dungeons", mapOf("coal" to 50, "silver" to 5))

    test("a value a formula writes out must exist on every server, also where only a run gives an answer") {
        findingsOf("fixture.ore.silver", rich, OreServer("lobby", mapOf("coal" to 30))) shouldBe
            (listOf("The ore `silver` does not exist on lobby.") to emptyList<String>())
    }

    test("a condition on what servers reported leaves out the servers it does not hold on") {
        val source = "if (fixture.ore.coal.deepest > 40) { fixture.ore.silver } else { fixture.ore.coal }"

        findingsOf(source, rich, OreServer("lobby", mapOf("coal" to 30))) shouldBe (emptyList<String>() to emptyList<String>())
        findingsOf(source, rich, OreServer("lobby", mapOf("coal" to 45))) shouldBe
            (listOf("The ore `silver` does not exist on lobby.") to emptyList<String>())
    }

    test("a formula that asks whether a server has a value may use it there") {
        val source = "if (fixture.ore.silver.deepest.orNull != null) { fixture.ore.silver } else { fixture.ore.coal }"

        findingsOf(source, rich, OreServer("lobby", mapOf("coal" to 30))) shouldBe (emptyList<String>() to emptyList<String>())
    }

    test("a formula asks whether a server has a value, and one that cannot tell only warns") {
        val source = "if (fixture.ore.silver.isOnServer) { fixture.ore.silver } else { fixture.ore.coal }"

        findingsOf(source, rich, OreServer("lobby", mapOf("coal" to 30))) shouldBe (emptyList<String>() to emptyList<String>())
        findingsOf(source, rich, OreServer("lobby", emptyMap(), lists = false)).first shouldBe emptyList()
    }

    test("a formula picks by the release of the server it runs on, so each branch is judged only on the servers that take it") {
        val source = "if (engine.release >= 2) { fixture.ore.silver } else { fixture.ore.coal }"
        val old = OreServer("lobby", mapOf("coal" to 30), release = 1)

        findingsOf(source, rich.copy(release = 2), old) shouldBe (emptyList<String>() to emptyList<String>())
        findingsOf(source, rich.copy(release = 2), old.copy(release = 2)) shouldBe
            (listOf("The ore `silver` does not exist on lobby.") to emptyList<String>())
        findingsOf(source, rich.copy(release = 2), old.copy(release = null)) shouldBe
            (
                emptyList<String>() to
                    listOf("The ore `silver` does not exist on lobby. Whether this formula uses it there shows only when it runs.")
            )
    }

    test("a value a server is too old for is wrong only on that server") {
        val deep = setup("server-findings-release") { formulaPage { definition("deep", vein, FixtureVein(FixtureOre("coal"), 100)) } }
        val coal = mapOf("coal" to 200)
        withSetup(deep, catalog = routeFixtureCatalog) { demo ->
            serve(OreServer("dungeons", coal, release = 2), OreServer("lobby", coal, release = 1), OreServer("arena", coal))
            settle()

            errorsOn(demo.named("deep")).map { it.message } shouldContainExactly listOf("On lobby: A vein this deep needs release 2.")
            warningsOn(demo.named("deep")) shouldContainExactly
                listOf("Nobody knows yet whether this fits arena: no report about the server itself came in.")
        }
    }

    test("a server whose release is unknown warns without blocking, and says why nobody knows it") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            val coal = mapOf(FixtureOre("coal") to FixtureOreFacts(50))
            val engines = listOf("dungeons", "lobby").map { Engine(EngineId(it)) }
            serve(
                listOf(GameServer("dungeons", connected = true), GameServer("lobby", connected = false)),
                mapOf(
                    FixtureOresDefinition.id to engines.map { FixtureOres(it, coal) },
                    FixtureGameDefinition.id to listOf(FixtureGame(engines.first(), release = null)),
                ),
            )
            settle()

            warningsOn(demo.named("vein")) shouldContainExactlyInAnyOrder
                listOf(
                    "Nobody can check whether this fits dungeons: a report about the server itself came in, and it cannot tell.",
                    "Nobody knows whether this fits lobby: offline, and no report about the server itself ever came in.",
                )
            warningsOn(demo.named("coal")).shouldBeEmpty()
            publicationBlockers().filter { it.primary?.resource == demo.named("vein") }.shouldBeEmpty()
        }
    }

    test("a finding that a server's release decided is outdated once the server runs another") {
        val picks =
            functionUse(context = listOf("protagonist" to ProtagonistDefinition.id.use()), parameters = emptyList(), result = ore)
        val source = "if (engine.release >= 2) { fixture.ore.silver } else { fixture.ore.coal }"
        val content =
            setup("server-findings-evidence") {
                formulaPage {
                    formula("pick", picks, source)
                    definition("gold", ore, FixtureOre("gold"))
                }
            }
        withSetup(content, catalog = routeFixtureCatalog) { demo ->
            val lobby = OreServer("lobby", mapOf("coal" to 30, "gold" to 1), release = 2)
            serve(lobby)
            settle()
            val judged = checks.findings()
            findings = { judged }

            commit(rename(demo.named("gold"), "kept")).shouldBeCommitted().statusesOf("server_lacks_value") shouldBe
                listOf(FindingStatus.CURRENT)

            serve(lobby.copy(release = 1))

            commit(rename(demo.named("gold"), "after")).shouldBeCommitted().statusesOf("server_lacks_value") shouldBe
                listOf(FindingStatus.OUTDATED)
        }
    }

    test("a condition only a run of the formula tells makes a missing value a warning") {
        findingsOf("if (deep) { fixture.ore.silver } else { fixture.ore.coal }", rich, OreServer("lobby", mapOf("coal" to 30))) shouldBe
            (
                emptyList<String>() to
                    listOf("The ore `silver` does not exist on lobby. Whether this formula uses it there shows only when it runs.")
            )
    }

    test("nothing is published while the realm did not read what its servers say, and a realm without servers is free") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            serve(OreServer("dungeons", emptyMap()))
            settle()
            errorsOn(demo.named("coal")).map { it.code } shouldBe listOf("server_lacks_value")

            owner.know(ServerKnowledge.UNKNOWN)
            settle()
            errorsOn(demo.named("coal")).map { it.message } shouldContainExactly
                listOf("Typewriter is still reading whether the servers have the ore `coal`.")
            publicationBlockers().filter { it.primary?.resource == demo.named("coal") }.map { it.code } shouldBe listOf("servers_unread")

            // The topology is known before the first read of the reports.
            owner.know(ServerKnowledge(mapOf("dungeons" to GameServer("dungeons", true)), emptyMap()))
            settle()
            errorsOn(demo.named("coal")).map { it.code } shouldBe listOf("servers_unread")

            serve()
            settle()
            errorsOn(demo.named("coal")).shouldBeEmpty()
        }
    }

    test("a reload reruns only the checks of what the server says something else about") {
        withSetup(page, catalog = routeFixtureCatalog, countsRuns = true) { demo ->
            serve(OreServer("dungeons", mapOf("coal" to 50, "gold" to 10)))
            val before = settledRuns()

            serve(OreServer("dungeons", mapOf("coal" to 50, "gold" to 10, "silver" to 5)))
            settle()
            rerunSince(before).shouldBeEmpty()

            serve(OreServer("dungeons", mapOf("coal" to 50)))
            settle()

            rerunSince(before).resources() shouldBe setOf(demo.named("gold"))
        }
    }

    test("a commit reply holds a finding current only while its revision has the answers the finding was judged on") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            serve(OreServer("dungeons", mapOf("gold" to 10)))
            settle()
            val judged = checks.findings()
            findings = { judged }

            // The coal and the vein both name the ore that is missing.
            commit(rename(demo.named("gold"), "kept")).shouldBeCommitted().statusesOf("server_lacks_value") shouldBe
                listOf(FindingStatus.CURRENT, FindingStatus.CURRENT)

            serve(OreServer("dungeons", mapOf("coal" to 50, "gold" to 10)))

            commit(rename(demo.named("gold"), "after")).shouldBeCommitted().statusesOf("server_lacks_value") shouldBe
                listOf(FindingStatus.OUTDATED, FindingStatus.OUTDATED)
        }
    }
}

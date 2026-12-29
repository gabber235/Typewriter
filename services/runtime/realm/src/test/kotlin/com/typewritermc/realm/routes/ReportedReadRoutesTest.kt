package com.typewritermc.realm.routes

import com.typewritermc.identity.EngineDefinition
import com.typewritermc.loader.api.GameServer
import com.typewritermc.realm.authoring.ServerKnowledge
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.OreServer
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.serve
import com.typewritermc.testing.routes.FixtureOreDefinition
import com.typewritermc.testing.routes.FixtureOreFactsDefinition
import com.typewritermc.testing.routes.FixtureVeinDefinition
import com.typewritermc.types.integer
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.record
import com.typewritermc.types.template
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.checking.ServerFact
import skirout.editor.v1.collection.CollectionReadSource
import skirout.editor.v1.collection.ReadCollectionResponse
import skirout.editor.v1.collection.ReportedOnServer
import skirout.editor.v1.collection.ReportedRows
import skirout.editor.v1.collection.ResourceFilter
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.SearchProvider
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.kernel.v1.resource_id.ResourceId
import java.math.BigInteger

/** What a creator can pick of the values the realm's game servers report. */
val ReportedReadRoutesTest by testSuite {
    fun ore(key: String) = DataValue.named(FixtureOreDefinition.id.namedUse(), DataValue.StringValueWrapper(key))

    fun reported(
        only: List<DataValue>? = null,
        type: TypeDefinitionId = FixtureOreDefinition.id,
    ) = CollectionReadSource.createReported(type = type, only = only)

    suspend fun RealmFixture.reading(
        source: CollectionReadSource = reported(),
        search: String = "",
        from: Int = 0,
        limit: Int = 10,
    ): ReportedRows {
        lateinit var rows: ReportedRows
        collectionReads { wire ->
            rows =
                wire
                    .read(readRequest(source = source, search = search, from = from, limit = limit))
                    .shouldBeInstanceOf<ReadCollectionResponse.ReportedWrapper>()
                    .value
        }
        return rows
    }

    suspend fun RealmFixture.refusal(
        source: CollectionReadSource,
        among: List<ResourceId>? = null,
        filter: ResourceFilter? = null,
    ): String {
        lateinit var message: String
        collectionReads { wire ->
            message =
                wire
                    .read(readRequest(source = source, among = among, filter = filter))
                    .shouldBeInstanceOf<ReadCollectionResponse.InvalidErrorWrapper>()
                    .value.diagnostics
                    .single()
                    .message
        }
        return message
    }

    fun ReportedRows.labels() = rows.map { it.label }

    fun ReportedOnServer.said() = Triple(answer.name, connected, detail)

    suspend fun withServers(test: suspend RealmFixture.() -> Unit) = RealmFixture.core(catalog = routeFixtureCatalog).use { it.test() }

    test("a value several servers have is one row, with what each of them says about it") {
        withServers {
            serve(
                OreServer("lobby", mapOf("coal" to 30), connected = false),
                OreServer("arena", null),
                OreServer("dungeons", mapOf("coal" to 50)),
            )

            val read = reading()

            read.total shouldBe 1
            read.guidance shouldBe "No report came in yet from arena."
            val coal = read.rows.single()
            coal.key shouldBe ore("coal")
            coal.label shouldBe "coal"
            coal.refusal shouldBe null
            coal.servers.map { it.said() } shouldBe
                listOf(
                    Triple("arena", true, null),
                    Triple("dungeons", true, "at most 50 deep"),
                    Triple("lobby", false, "at most 30 deep"),
                )
            coal.servers
                .first()
                .answer.says shouldBe ServerFact.UNREPORTED
        }
    }

    test("a value one server lacks stays visible and says why it cannot be chosen, also while that server is offline") {
        withServers {
            serve(OreServer("dungeons", mapOf("coal" to 50, "gold" to 10)), OreServer("lobby", mapOf("coal" to 30), connected = false))

            reading().rows.associate { it.label to it.refusal } shouldBe mapOf("coal" to null, "gold" to "Does not exist on lobby.")
        }
    }

    test("a search ranks every reported value before the range is taken") {
        withServers {
            serve(OreServer("dungeons", listOf("deepgold", "gold", "goldrose", "iron").associateWith { 1 }))

            reading(search = "GOLD", limit = 2).let { it.labels() to it.total } shouldBe (listOf("gold", "goldrose") to 3)
            reading(search = "gold", from = 2).labels() shouldBe listOf("deepgold")
        }
    }

    test("a server itself is chosen by its name, also while it is offline") {
        withServers {
            val servers = CollectionReadSource.createReported(type = EngineDefinition.id, only = null)
            val editor =
                views.read { it.catalog.presentationMaterials }.single {
                    it.role == PresentationRole.INSPECTOR && it.subject == EngineDefinition.id.template()
                }
            editor.layout.element
                .shouldBeInstanceOf<PresentationElement.SearchInputWrapper>()
                .value.provider shouldBe SearchProvider.createReported(type = EngineDefinition.id)
            reading(servers).guidance shouldBe "Typewriter is still reading which servers there are."
            serve(OreServer("survival", null), OreServer("lobby", null, connected = false))

            val read = reading(servers)
            read.guidance shouldBe null
            read.labels() shouldBe listOf("lobby", "survival")
            reading(servers, search = "surv").labels() shouldBe listOf("survival")
            val lobby = read.rows.first().key
            reading(CollectionReadSource.createReported(type = EngineDefinition.id, only = listOf(lobby))).labels() shouldBe listOf("lobby")
        }
    }

    test("only the asked values are found, and none when nothing is asked") {
        withServers {
            serve(OreServer("dungeons", mapOf("coal" to 50, "gold" to 10)))

            reading(reported(only = listOf(ore("gold"), ore("silver")))).let { it.labels() to it.total } shouldBe (listOf("gold") to 1)
            reading(reported(only = listOf(ore("gold"))), search = "coal").total shouldBe 0
            reading(reported(only = emptyList())).total shouldBe 0
        }
    }

    test("a creator can write out a value no server listed, until a report says it does not exist") {
        withServers {
            serve(OreServer("arena", null))
            reading(search = "silver").rows.map { it.key to it.refusal } shouldBe listOf(ore("silver") to null)
            reading(reported(only = listOf(ore("silver")))).labels() shouldBe listOf("silver")
            reading(search = "silver ore 3").total shouldBe 0

            serve(OreServer("arena", mapOf("coal" to 5)))
            reading(search = "silver").total shouldBe 0
            reading(reported(only = listOf(ore("silver")))).total shouldBe 0
        }
    }

    test("a creator hears why nothing is listed") {
        withServers {
            reading().guidance shouldBe "Typewriter is still reading what the servers have."

            owner.know(ServerKnowledge(mapOf("arena" to GameServer("arena", true)), emptyMap()))
            reading().guidance shouldBe "Typewriter is still reading what the servers have."

            serve()
            reading().guidance shouldBe "This realm has no game servers that could list anything."

            serve(OreServer("arena", mapOf("coal" to 5)))
            reading().guidance shouldBe null

            serve(OreServer("arena", emptyMap(), lists = false), OreServer("lobby", null))
            reading().guidance shouldBe "No report came in yet from lobby. arena cannot list these."
            // Not knowing is no reason to refuse what a creator writes out.
            reading(search = "silver").rows.map { it.refusal } shouldBe listOf(null)
        }
    }

    test("a value that holds a reported one leads to what each server allows, and says where it does not fit") {
        val veins = { only: List<DataValue>? -> reported(only, FixtureVeinDefinition.id) }

        fun vein(depth: Long) =
            DataValue.named(
                FixtureVeinDefinition.id.namedUse(),
                DataValue.record(mapOf("ore" to ore("coal"), "depth" to DataValue.integer(BigInteger.valueOf(depth)))),
            )

        withServers {
            serve(OreServer("dungeons", mapOf("coal" to 50, "gold" to 10)), OreServer("lobby", mapOf("coal" to 30), connected = false))

            reading(veins(null)).rows.associate { it.label to it.refusal } shouldBe
                mapOf("coal" to null, "gold" to "Does not exist on lobby.")
            val deepest = reading(veins(null), search = "coal@").rows
            deepest.map { it.label to it.refusal } shouldBe
                listOf("coal@50" to "On lobby: `coal` lies at most 30 deep.", "coal@30" to null)
            deepest.first().servers.map { it.said() } shouldBe
                listOf(Triple("dungeons", true, null), Triple("lobby", false, "`coal` lies at most 30 deep."))
            reading(veins(null), search = "coal@7").rows.map { it.key to it.refusal } shouldBe listOf(vein(7) to null)
            reading(veins(listOf(vein(7), vein(50)))).rows.map { it.label to it.refusal } shouldBe
                listOf("coal@50" to "On lobby: `coal` lies at most 30 deep.", "coal@7" to null)
        }
    }

    test("a read about a type nobody reports, a value of another type or resources is refused") {
        withServers {
            refusal(reported(type = FixtureOreFactsDefinition.id)) shouldContain "Servers report nothing about this type."
            refusal(reported(only = listOf(DataValue.StringValueWrapper("coal")))) shouldContain "no ore"
            refusal(reported(only = List(201) { ore("coal") })) shouldContain "at most 200 values"
            refusal(reported(), among = listOf(ResourceId(value = "coal"))) shouldContain "no resources"
            refusal(reported(), filter = ResourceFilter.AllWrapper(emptyList())) shouldContain "no resources"
        }
    }
}

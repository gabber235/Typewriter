package com.typewritermc.realm.testing

import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.loader.api.GameServer
import com.typewritermc.realm.authoring.ServerKnowledge
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.StoredCodec
import com.typewritermc.testing.routes.FixtureGame
import com.typewritermc.testing.routes.FixtureGameDefinition
import com.typewritermc.testing.routes.FixtureOre
import com.typewritermc.testing.routes.FixtureOreFacts
import com.typewritermc.testing.routes.FixtureOres
import com.typewritermc.testing.routes.FixtureOresDefinition
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId

/**
 * A game server called [name] and the ores it last reported, each with how deep it lies there, or null when it never did.
 * Without [lists] it reported that it cannot tell which it has. It runs [release] of its game, or never said which.
 */
data class OreServer(
    val name: String,
    val ores: Map<String, Int>?,
    val connected: Boolean = true,
    val lists: Boolean = true,
    val release: Int? = null,
)

/** The report a server of engine [engine] stores about [ores]. */
fun oreReport(
    engine: String,
    ores: Map<String, Int>?,
): FixtureOres =
    FixtureOres(Engine(EngineId(engine)), ores?.entries?.associate { (key, deepest) -> FixtureOre(key) to FixtureOreFacts(deepest) })

/** Tells the Realm that exactly [servers] are its game servers, as its topology and their stored reports do. */
suspend fun RealmFixture.serve(vararg servers: OreServer) {
    serve(
        servers.map { GameServer(it.name, it.connected) },
        mapOf(
            FixtureOresDefinition.id to
                servers.filter { it.ores != null }.map { server -> oreReport(server.name, server.ores.takeIf { server.lists }) },
            FixtureGameDefinition.id to
                servers.filter { it.release != null }.map { FixtureGame(Engine(EngineId(it.name)), it.release) },
        ),
    )
}

/** As above for reports of any type, by that type. Each of [servers] runs the engine of its name. */
suspend fun RealmFixture.serve(
    servers: List<GameServer>,
    reports: Map<TypeDefinitionId, List<ServerReport>>,
) {
    val codec = views.read { StoredCodec(it.catalog.checked, it.catalog.nativeBindings) }
    val stored =
        reports.mapValues { (_, sent) ->
            sent.associate { it.engine.id.value to DataValue.serializer.toJson(codec.encode(it)) }
        }
    owner.know(ServerKnowledge(servers.associateBy { it.name }, stored))
}
